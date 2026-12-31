import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var controller: CorrectionController!
    private var model: AppModel!
    private var window: MainWindow!
    private let popover = NSPopover()
    private let menu = NSMenu()
    private let volumeKeys = VolumeKeys()
    private let hud = VolumeHUD()
    private let musicRate = MusicSampleRate()
    private var paneChange: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let filters = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Flatroom/Filters")
        try? FileManager.default.createDirectory(at: filters, withIntermediateDirectories: true)
        controller = CorrectionController(filtersURL: filters)
        let updater = Updater.isAvailable ? Updater() : nil
        model = AppModel(controller: controller, updater: updater)
        controller.onChange = { [weak self] in
            self?.model.refresh()
            self?.refreshIcon()
        }
        window = MainWindow(model: model) { [weak self] in self?.watchWhatIsShown() }
        paneChange = model.$pane.receive(on: RunLoop.main).sink { [weak self] _ in self?.watchWhatIsShown() }

        NSApp.mainMenu = mainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu.delegate = self
        // A click opens the panel; a right click (or ⌃ click), the menu.
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        popover.behavior = .transient
        popover.delegate = self
        popover.contentSize = MenuPanel.size
        popover.contentViewController = NSHostingController(rootView: MenuPanel(model: model) { [weak self] in
            self?.popover.performClose(nil)
            self?.window.show()
        })
        refreshIcon()

        Log.write("launched, filters: \(controller.filters)")
        controller.start()

        // Only when the interface is the system output; otherwise the keys stay with macOS.
        volumeKeys.shouldHandle = { [weak self] in
            guard let controller = self?.controller else { return false }
            return controller.isRunning && controller.isSystemOutput
        }
        volumeKeys.onKey = { [weak self] key, fine in self?.handle(key, fine: fine) }
        volumeKeys.start()

        musicRate.onRate = { [weak self] rate in self?.controller.matchSourceRate(rate) }
        musicRate.start()

        updater?.isInUse = { [weak self] in
            guard let self else { return false }
            return self.popover.isShown || self.window.isVisible || self.model.isImporting
        }
        updater?.start()

        // Without a filter there is nothing to correct with: show where to get one.
        if controller.filters.isEmpty { window.show(.outputs) }
    }

    // Opening Flatroom through a symlink (the Homebrew install in ~/Applications) can hand the
    // link itself to the app as a document. Flatroom opens no documents, so ignore it; without
    // this AppKit shows "cannot open files in the symbolic link format".
    func application(_ application: NSApplication, open urls: [URL]) {
        Log.write("ignored open request: \(urls.map(\.path))")
    }

    /// Opening the app again (Finder, Spotlight) brings the window up.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window.show()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        musicRate.stop()
        controller.stopForQuit()
    }

    // MARK: Volume

    private func handle(_ key: VolumeKeys.Key, fine: Bool) {
        let step: Float = fine ? 1 / 64 : 1 / 16
        switch key {
        case .mute:
            controller.muted.toggle()
        case .up, .down:
            let delta = key == .up ? step : -step
            // Snap to the step grid like macOS, then move one step.
            let snapped = (controller.volume / step).rounded() * step
            controller.volume = min(1, max(0, snapped + delta))
            controller.muted = false
        }
        hud.show(volume: controller.volume, muted: controller.muted)
        model.refresh()
    }

    // MARK: Icon

    private func refreshIcon() {
        let icon: StatusIcon.State
        switch controller.state {
        case .running: icon = controller.bypass ? .bypass : .correcting
        case .failed: icon = .failed
        case .starting: icon = .starting
        case .waiting: icon = .waiting
        case .disabled: icon = .off
        }
        statusItem.button?.image = StatusIcon.image(icon)
        // Not a tooltip: when macOS misses the pointer leaving the icon, one stays up for good.
        statusItem.button?.setAccessibilityHelp(model.statusLine)

        // The interface's clock rate next to the icon while correcting, e.g. "44.1" or "96".
        if let rate = model.sampleRate {
            statusItem.button?.attributedTitle = NSAttributedString(string: FilterInfo.kilohertz(rate), attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                .baselineOffset: 0.5,
            ])
            statusItem.button?.imagePosition = .imageLeading
        } else {
            statusItem.button?.title = ""
            statusItem.button?.imagePosition = .imageOnly
        }
    }

    // MARK: Panel

    @objc private func statusClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else if popover.isShown {
            popover.performClose(nil)
        } else if let button = statusItem.button {
            NSApp.activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func popoverWillShow(_ notification: Notification) { watchWhatIsShown(panel: true) }
    func popoverDidClose(_ notification: Notification) { watchWhatIsShown(panel: false) }

    /// The live curves and the lists are only kept up to date while someone can see them.
    private func watchWhatIsShown(panel: Bool? = nil) {
        let panel = panel ?? popover.isShown
        model.live.watch(.panel, panel)
        model.live.watch(.window, window.isInSight && model.pane == .home)
        if panel || window.isVisible { model.startPolling() } else { model.stopPolling() }
    }

    // MARK: Menus

    /// The right-click menu holds what the panel doesn't: the state in words, the window and Quit.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let state = NSMenuItem(title: model.statusLine, action: nil, keyEquivalent: "")
        state.isEnabled = false
        menu.addItem(state)
        menu.addItem(.separator())
        menu.addItem(item("Open Flatroom…", #selector(openWindow)))
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(item(controller.enabled ? "Switch Correction Off" : "Switch Correction On", #selector(toggleEnabled)))
        menu.addItem(item("Quit Flatroom", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
    }

    private func item(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? self
        return item
    }

    /// Seen only while the window is open, but it is also what makes ⌘W, ⌘, and ⌘Q work.
    private func mainMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            parent.submenu = menu
            main.addItem(parent)
        }
        add("Flatroom", [item("Settings…", #selector(openSettings), key: ","), .separator(),
                         item("Quit Flatroom", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp)])
        // Typing a filter's name needs these.
        add("Edit", [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                     ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")]
            .map { NSMenuItem(title: $0.0, action: $0.1, keyEquivalent: $0.2) })
        add("Window", [NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"),
                       NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")])
        return main
    }

    // MARK: Actions

    @objc private func openWindow() { window.show() }
    @objc private func openSettings() { window.show(.settings) }
    @objc private func toggleEnabled() { model.setMode(controller.enabled ? .off : .corrected) }
}
