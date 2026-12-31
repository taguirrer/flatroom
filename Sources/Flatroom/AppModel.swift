import AppKit
import ApplicationServices
import AudioEngine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// The controller's state as the panel and the window show it, and what they can do to it.
/// Without a controller it holds sample data (see `Demo`): everything moves, nothing is touched.
final class AppModel: ObservableObject {
    /// The one question about the correction, in the three answers it has.
    enum Mode: Hashable {
        /// Through the filter.
        case corrected
        /// Through Flatroom, as loud and as late as with the filter, but without it: for comparing.
        case bypass
        /// Straight to the output, without Flatroom or its latency.
        case off
    }

    struct Output: Identifiable, Equatable {
        let uid: String
        let name: String
        var filter: String?
        var isSystem = false
        var isCorrected = false
        var id: String { uid }
    }

    struct AudioApp: Identifiable {
        /// The app's own and its helpers': a browser plays through one of those.
        let bundleIDs: [String]
        let name: String
        let icon: NSImage?
        /// It plays straight to the output, uncorrected.
        var isDirect: Bool
        var id: String { name }
    }

    struct Notice: Identifiable, Equatable {
        let color: Color
        let text: String
        var id: String { text }
    }

    @Published private(set) var state: CorrectionController.State = .disabled
    @Published private(set) var mode: Mode = .corrected
    @Published private(set) var volume: Float = 1
    @Published private(set) var muted = false
    @Published private(set) var outputs: [Output] = []
    @Published private(set) var filters: [FilterInfo] = []
    @Published private(set) var activeFilter: String?
    @Published private(set) var apps: [AudioApp] = []
    @Published private(set) var callsUncorrected = true
    @Published private(set) var autoSampleRate = true
    @Published private(set) var opensAtLogin = false
    @Published private(set) var hasVolumeKeys = false
    /// The loudest the output has been since the panel or the window opened, in dBFS.
    @Published private(set) var peakDB: Double?
    @Published private(set) var isImporting = false
    /// About calls and room-measuring apps, which change what is corrected on their own.
    @Published private(set) var appNotices: [Notice] = []
    @Published var pane: Pane = .home

    let live: LiveSpectrum
    /// Nil in a build that can't update itself.
    let updater: Updater?
    private let controller: CorrectionController?
    private var isSystemOutput = true
    private var poll: Timer?
    private var isReadingPeak = false

    init(controller: CorrectionController, updater: Updater?) {
        self.controller = controller
        self.updater = updater
        live = LiveSpectrum(controller: controller)
        refresh()
    }

    // MARK: Reading

    /// Copies what is cheap to read; `refreshLists` does the rest, only while something shows it.
    func refresh() {
        guard let controller else { return }
        set(\.state, controller.state)
        set(\.mode, !controller.enabled ? .off : controller.bypass ? .bypass : .corrected)
        set(\.volume, controller.volume)
        set(\.muted, controller.muted)
        set(\.activeFilter, controller.activeFilter)
        set(\.callsUncorrected, controller.callsUncorrected)
        set(\.autoSampleRate, controller.autoSampleRate)
        isSystemOutput = controller.isSystemOutput
        if !isRunning { set(\.peakDB, nil) }
        if poll != nil { refreshLists() }
    }

    private func refreshLists() {
        guard let controller else { return }
        controller.reloadFilters()
        set(\.filters, controller.filters.map { FilterInfo.read($0, in: controller.filtersURL) })

        let system = (try? AudioDevice.defaultOutput())?.uid
        set(\.outputs, ((try? AudioDevice.all()) ?? [])
            .filter { $0.outputChannels >= 2 && !$0.uid.hasPrefix("flatroom.") }
            .map { Output(uid: $0.uid, name: $0.name, filter: controller.deviceFilters[$0.uid],
                          isSystem: $0.uid == system, isCorrected: $0.name == runningDevice) })

        // The chosen apps, plus any that has opened audio: a DAW shows up once it has been launched.
        let own = Bundle.main.bundleIdentifier, playing = audioProcessBundleIDs()
        let candidates = controller.excludedApps + playing.filter { id in
            guard id != own, !controller.excludedApps.contains(id),
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return false }
            return !url.path.hasPrefix("/System/Library/")  // macOS's own agents
        }
        let found = Dictionary(grouping: candidates, by: Self.appName).map { name, ids in
            // The app itself has the shortest path: its helpers are inside it.
            let paths = ids.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path }
            return AudioApp(bundleIDs: ids.sorted(), name: name,
                            icon: paths.min { $0.count < $1.count }.map { NSWorkspace.shared.icon(forFile: $0) },
                            isDirect: ids.allSatisfy(controller.excludedApps.contains))
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if found.map(\.bundleIDs) != apps.map(\.bundleIDs) || found.map(\.isDirect) != apps.map(\.isDirect) { apps = found }

        var notices: [Notice] = []
        if !controller.callApps.isEmpty {
            let names = controller.callApps.map(Self.appName).joined(separator: ", ")
            notices.append(Notice(color: .green, text: "In a call: \(names) plays directly, without correction or latency"))
        }
        if isRunning {
            for id in playing where CorrectionController.isMeasurementApp(id) {
                notices.append(controller.excludedApps.contains(id)
                    ? Notice(color: .green, text: "\(Self.appName(id)) plays directly: ready to measure the room")
                    : Notice(color: .orange, text: "\(Self.appName(id)) plays corrected: to measure the room, switch it on in Apps"))
            }
        }
        set(\.appNotices, notices)

        set(\.opensAtLogin, SMAppService.mainApp.status == .enabled)
        set(\.hasVolumeKeys, AXIsProcessTrusted())
    }

    /// Published values redraw every view, so they are only written when they change.
    private func set<Value: Equatable>(_ path: ReferenceWritableKeyPath<AppModel, Value>, _ value: Value) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    /// While the panel or the window is open: the lists, and the peak once a second.
    func startPolling() {
        guard controller != nil, poll == nil else { return }
        peakDB = nil
        readPeak(discard: true)
        var ticks = 0
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            ticks += 1
            self?.readPeak()
            if ticks % 3 == 0 { self?.refreshLists() }
        }
        RunLoop.main.add(timer, forMode: .common)
        poll = timer
        refresh()
    }

    func stopPolling() {
        poll?.invalidate()
        poll = nil
    }

    /// The first reading covers all the time nobody was looking, so it is thrown away.
    private func readPeak(discard: Bool = false) {
        guard !isReadingPeak else { return }
        isReadingPeak = true
        controller?.readPeak { [weak self] peak in
            guard let self else { return }
            self.isReadingPeak = false
            guard !discard, let peak, peak > 0 else { return }
            self.set(\.peakDB, max(self.peakDB ?? -200, Double(20 * log10(peak))))
        }
    }

    // MARK: In words

    var isRunning: Bool { runningDevice != nil }

    var runningDevice: String? {
        if case let .running(device, _, _) = state { return device }
        return nil
    }

    var sampleRate: Int? {
        if case let .running(_, rate, _) = state { return rate }
        return nil
    }

    var latencyMs: Int? {
        if case let .running(_, _, latency) = state { return latency }
        return nil
    }

    var activeInfo: FilterInfo? { filters.first { $0.name == activeFilter } }

    var stateColor: Color {
        switch state {
        case .running: return mode == .bypass ? .orange : .green
        case .starting, .waiting: return .orange
        case .failed: return .red
        case .disabled: return .quiet
        }
    }

    /// What Flatroom is doing, as the heading of the window.
    var headline: String {
        switch state {
        case .disabled: return "Correction is off"
        case .waiting: return "Waiting for an output"
        case .starting: return "Starting…"
        case .failed: return "Couldn't start"
        case let .running(device, _, _): return mode == .bypass ? "Bypassing \(device)" : "Correcting \(device)"
        }
    }

    /// The same in one short line, for the sidebar and the right-click menu.
    var statusLine: String {
        guard let runningDevice, let sampleRate, let latencyMs else { return headline }
        return "\(mode == .bypass ? "Bypass" : "Correcting") · \(runningDevice) · \(FilterInfo.kilohertz(sampleRate)) kHz · \(latencyMs) ms"
    }

    /// Only what is out of the ordinary; while all is well there is nothing to say.
    var notices: [Notice] {
        var lines: [Notice] = []
        switch state {
        case .waiting:
            lines.append(Notice(color: .orange, text: filters.isEmpty
                ? "No filters yet: make or import one to start"
                : "No connected output has a filter: choose one for it"))
        case .starting:
            lines.append(Notice(color: .orange, text: "Starting: macOS may ask to allow System Audio Recording"))
        case let .failed(why):
            lines.append(Notice(color: .red, text: "Couldn't start: \(why)"))
        case let .running(device, rate, _):
            if !isSystemOutput {
                lines.append(Notice(color: .orange, text: "The system output has no filter: only what plays to \(device) is corrected"))
            }
            if live.hasNoFilter {
                lines.append(Notice(color: .orange, text: "This filter has no \(FilterInfo.kilohertz(rate)) kHz version: playing uncorrected"))
            }
            if isClipping { lines.append(Notice(color: .red, text: "The output is clipping: turn the volume down a little")) }
        case .disabled: break
        }
        return lines + appNotices
    }

    var isClipping: Bool { (peakDB ?? -200) > -0.1 }

    var volumeLine: String {
        let gain = CorrectionController.gain(volume: volume, muted: muted)
        return gain > 0 ? FilterInfo.decibels(Double(20 * log10(gain)), digits: 0) : "Muted"
    }

    /// "Google Chrome" for both com.google.Chrome and its helper (which is what plays a web call).
    static func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
            .replacingOccurrences(of: #" Helper( \(.*\))?$"#, with: "", options: .regularExpression)
    }

    // MARK: Doing

    func setMode(_ new: Mode) {
        mode = new
        // Bypass first, so that switching on from off starts in the right one.
        if new != .off { controller?.bypass = new == .bypass }
        if let controller, controller.enabled != (new != .off) { controller.enabled = new != .off }
        controller?.onChange?()
    }

    func setVolume(_ new: Float) {
        volume = new
        muted = false
        controller?.volume = new
        if controller?.muted == true { controller?.muted = false }
    }

    func toggleMute() {
        muted.toggle()
        controller?.muted = muted
    }

    func setFilter(_ name: String?, for uid: String) {
        if let index = outputs.firstIndex(where: { $0.uid == uid }) { outputs[index].filter = name }
        controller?.deviceFilters[uid] = name
    }

    func setDirect(_ app: AudioApp, _ direct: Bool) {
        if let index = apps.firstIndex(where: { $0.id == app.id }) { apps[index].isDirect = direct }
        guard let controller else { return }
        let others = controller.excludedApps.filter { !app.bundleIDs.contains($0) }
        controller.excludedApps = others + (direct ? app.bundleIDs : [])
    }

    func setCallsUncorrected(_ on: Bool) {
        callsUncorrected = on
        controller?.callsUncorrected = on
    }

    func setAutoSampleRate(_ on: Bool) {
        autoSampleRate = on
        controller?.autoSampleRate = on
    }

    func setOpensAtLogin(_ on: Bool) {
        guard controller != nil else { return opensAtLogin = on }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            Log.write("login item: \(error)")
            NSAlert(error: error).runModal()
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    func openGuide() {
        open("https://github.com/taguirrer/flatroom/blob/main/docs/measuring.md")
    }

    func openLog() {
        NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Flatroom.log"))
    }

    func showFilters(_ name: String? = nil) {
        guard let folder = controller?.filtersURL else { return }
        if let name {
            NSWorkspace.shared.activateFileViewerSelecting([folder.appendingPathComponent(name)])
        } else {
            NSWorkspace.shared.open(folder)
        }
    }

    private func open(_ address: String) {
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    /// Builds a filter from impulse-response WAVs (e.g. REW's "Export filter impulse response").
    func importFilter() {
        guard let folder = controller?.filtersURL, !isImporting else { return }
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.title = "Import Filter"
        panel.message = "Choose the filter's impulse response: one WAV, or one per sample rate (192 kHz gives the best result)."
        panel.allowedContentTypes = [.wav]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let urls = panel.urls

        let alert = NSAlert()
        alert.messageText = "Filter name"
        alert.informativeText = "Shown in Outputs. Importing again with the same name replaces it."
        let field = NSTextField(string: urls[0].deletingPathExtension().lastPathComponent)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Import")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !name.hasPrefix(".") else { return }

        isImporting = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // Build it aside, then swap it in, so the engine never loads a half-written filter.
            let staging = folder.appendingPathComponent(".import-\(UUID().uuidString)")
            let target = folder.appendingPathComponent(name)
            var failure: Error?
            do {
                try FilterImport.importFilter(from: urls, to: staging)
                if FileManager.default.fileExists(atPath: target.path) {
                    _ = try FileManager.default.replaceItemAt(target, withItemAt: staging)
                } else {
                    try FileManager.default.moveItem(at: staging, to: target)
                }
                Log.write("imported filter \(name) from \(urls.map(\.lastPathComponent))")
            } catch {
                try? FileManager.default.removeItem(at: staging)
                Log.write("import failed: \(error)")
                failure = error
            }
            DispatchQueue.main.async {
                self?.isImporting = false
                if let failure { NSAlert(error: failure).runModal() } else { self?.controller?.reloadFilters(replaced: name) }
                self?.refresh()
            }
        }
    }

    // MARK: Sample data

    enum Sample: String { case running, bypass, off, waiting, starting, failed, new, call }

    init(sample: Sample) {
        controller = nil
        updater = Updater()
        updater?.pretend(.upToDate)
        live = LiveSpectrum(controller: nil)
        let icon = { (path: String) in NSWorkspace.shared.icon(forFile: path) }
        filters = [FilterInfo(name: "studio-linear", kind: "Linear phase", gainDB: -6.5, rates: [44100, 48000, 88200, 96000, 192_000]),
                   FilterInfo(name: "studio-minimum", kind: "Minimum phase", gainDB: -6.5, rates: [44100, 48000, 88200, 96000, 192_000])]
        outputs = [Output(uid: "usb", name: "USB Interface", filter: "studio-linear", isSystem: true, isCorrected: true),
                   Output(uid: "mac", name: "MacBook Pro Speakers"), Output(uid: "tv", name: "HDMI Display")]
        apps = [AudioApp(bundleIDs: ["facetime"], name: "FaceTime", icon: icon("/System/Applications/FaceTime.app"), isDirect: false),
                AudioApp(bundleIDs: ["garageband"], name: "GarageBand", icon: icon("/Applications/GarageBand.app"), isDirect: true),
                AudioApp(bundleIDs: ["music"], name: "Music", icon: icon("/System/Applications/Music.app"), isDirect: false)]
        (volume, activeFilter, peakDB, hasVolumeKeys) = (0.76, "studio-linear", -7.2, true)
        state = .running(device: "USB Interface", sampleRate: 48000, latencyMs: 352)
        func stop(_ new: CorrectionController.State) {
            (state, activeFilter, peakDB) = (new, nil, nil)
            outputs[0].isCorrected = false
        }
        switch sample {
        case .running: break
        case .bypass: mode = .bypass
        case .off:
            mode = .off
            stop(.disabled)
        case .waiting:
            stop(.waiting(""))
            outputs.removeFirst()
            outputs[0].isSystem = true
        case .starting: stop(.starting)
        case .failed: stop(.failed("create tap: error 560947818"))
        case .new:
            stop(.waiting(""))
            filters = []
            outputs[0].filter = nil
        case .call:
            peakDB = 0.4
            appNotices = [Notice(color: .green, text: "In a call: FaceTime plays directly, without correction or latency")]
        }
        live.pretend(playing: isRunning, bypassed: mode == .bypass)
    }
}
