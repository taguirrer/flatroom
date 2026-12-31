import AudioEngine
import Foundation
import Sparkle

/// Updates an app that was downloaded, with Sparkle: once a day it reads the list of versions
/// published with each release and downloads the new one in the background. Installing restarts
/// Flatroom, which takes the correction away for a moment, so that waits until nothing has played
/// for a while, or until Flatroom quits.
///
/// Both the list and the app have to be signed with the key whose public half scripts/build-app.sh
/// puts in Info.plist. Asked by the user, Sparkle shows its own windows: what is new, and how the
/// download goes.
final class Updater: NSObject, ObservableObject, SPUUpdaterDelegate {
    enum Status: Equatable {
        case idle
        case upToDate
        /// This is the first run of a version that was just installed.
        case updated
        case downloading(String)
        /// Downloaded and checked, waiting for its moment.
        case ready(String)
        case installing(String)
        case checkFailed
        /// Opened from the disk image, or from where macOS keeps apps that were never moved.
        case cannotReplaceItself
        case installFailed
    }

    /// Only a build made to be downloaded says where its updates are.
    static let isAvailable = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil

    @Published private(set) var status = Status.idle
    @Published private(set) var isAutomatic = true
    /// Whether the user has Flatroom open in front of them, which is no time to restart it.
    var isInUse: () -> Bool = { false }

    /// How long nothing has to have played: longer than the pause between two songs or videos.
    private static let quietTime: TimeInterval = 60
    private static let installingKey = "installingUpdate"

    private var sparkle: SPUUpdater?
    /// Closes the app, replaces it and opens it again. Until it is called, quitting installs too.
    private var install: (() -> Void)?
    private var quietSince: Date?
    private var watch: Timer?

    func start() {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if let installing = UserDefaults.standard.string(forKey: Self.installingKey) {
            UserDefaults.standard.removeObject(forKey: Self.installingKey)
            if installing == build {
                Log.write("update: now running \(Self.version)")
                status = .updated
            }
        }
        let sparkle = SPUUpdater(hostBundle: .main, applicationBundle: .main,
                                 userDriver: SPUStandardUserDriver(hostBundle: .main, delegate: nil), delegate: self)
        self.sparkle = sparkle
        isAutomatic = sparkle.automaticallyChecksForUpdates
        do {
            try sparkle.start()
        } catch {
            failed(error)
        }
    }

    /// Kept by Sparkle in the app's settings. Off, nothing is looked for unless the user asks.
    func setAutomatic(_ on: Bool) {
        isAutomatic = on
        sparkle?.automaticallyChecksForUpdates = on
        sparkle?.automaticallyDownloadsUpdates = on
    }

    func checkNow() { sparkle?.checkForUpdates() }

    /// Without waiting for silence: the user asked.
    func installNow() {
        guard let install, case let .ready(version) = status else { return }
        Log.write("update: installing \(version)")
        status = .installing(version)
        stopWatching()
        install()
    }

    /// Puts the updater in `status` without doing anything, for `Demo`.
    func pretend(_ status: Status) { self.status = status }

    // MARK: In words

    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"

    /// What the updater is doing or last found.
    var line: String {
        switch status {
        case .idle: return lastCheck.map { "Last checked \($0)" } ?? "Not checked yet"
        case .upToDate: return "Up to date" + (lastCheck.map { " · checked \($0)" } ?? "")
        case .updated: return "Just updated to this version"
        case let .downloading(version): return "Downloading \(version)…"
        case let .ready(version): return isAutomatic ? "\(version) is ready: installs when nothing is playing"
                                                     : "\(version) is ready: installs when Flatroom quits"
        case let .installing(version): return "Installing \(version)…"
        case .checkFailed: return "Couldn't check for updates: see the log"
        case .cannotReplaceItself: return "Move Flatroom to Applications to update it"
        case .installFailed: return "Couldn't install the new version: see the log"
        }
    }

    /// "today at 12:41", in the app's language and with the clock of the user's region.
    private var lastCheck: String? {
        guard let date = sparkle?.lastUpdateCheckDate else { return nil }
        let format = DateFormatter()
        format.locale = Locale(languageCode: .english, languageRegion: Locale.current.region)
        format.dateStyle = .medium
        format.timeStyle = .short
        format.doesRelativeDateFormatting = true
        format.formattingContext = .middleOfSentence
        return format.string(from: date)
    }

    // MARK: Waiting for silence

    private func startWatching() {
        guard watch == nil else { return }
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.installIfQuiet() }
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }

    private func stopWatching() {
        watch?.invalidate()
        watch = nil
        quietSince = nil
    }

    /// A call counts as playing: its app holds the output open even while nobody talks.
    private func installIfQuiet() {
        guard isAutomatic, !isInUse(), !isAnotherAppPlaying() else { return quietSince = nil }
        let since = quietSince ?? Date()
        quietSince = since
        if Date().timeIntervalSince(since) >= Self.quietTime { installNow() }
    }

    // MARK: What Sparkle says

    func updater(_ updater: SPUUpdater, willDownloadUpdate item: SUAppcastItem, with request: NSMutableURLRequest) {
        Log.write("update: downloading \(item.displayVersionString)")
        status = .downloading(item.displayVersionString)
    }

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock install: @escaping () -> Void) -> Bool {
        Log.write("update: \(item.displayVersionString) is ready")
        UserDefaults.standard.set(item.versionString, forKey: Self.installingKey)
        self.install = install
        status = .ready(item.displayVersionString)
        startWatching()
        return true
    }

    /// The user said yes in Sparkle's window.
    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        UserDefaults.standard.set(item.versionString, forKey: Self.installingKey)
        status = .installing(item.displayVersionString)
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        Log.write("update: \(Self.version) is up to date")
        if install == nil { status = .upToDate }
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) { failed(error) }

    /// The user closed the window that offered it, so a download may have been left halfway.
    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        if case .downloading = status { status = .idle }
    }

    private func failed(_ error: Error) {
        let code = (error as NSError).domain == SUSparkleErrorDomain ? (error as NSError).code : 0
        let ended = [SUError.noUpdateError, .installationCanceledError].map { Int($0.rawValue) }
        guard !ended.contains(code) else { return }
        Log.write("update: \(error.localizedDescription) (\((error as NSError).domain) \((error as NSError).code))")
        if case .installing = status {
            UserDefaults.standard.removeObject(forKey: Self.installingKey)
            install = nil
            status = .installFailed
        } else if install == nil {
            let misplaced = [SUError.runningFromDiskImageError, .runningTranslocated].map { Int($0.rawValue) }
            status = misplaced.contains(code) ? .cannotReplaceItself : .checkFailed
        }
    }
}
