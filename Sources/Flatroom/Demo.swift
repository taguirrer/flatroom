import AppKit
import SwiftUI

/// The panel and the window with sample data, without touching the audio or the settings:
///
/// - `Flatroom --snapshot <folder> [--light]` draws them all to PNG files.
/// - `Flatroom --demo window:outputs` (or `panel`, or either with a state: `panel:bypass`,
///   `window:home:new`) puts one on screen for `--seconds`, to look at the glass, which a
///   snapshot can't draw. The states are `AppModel.Sample`'s.
enum Demo {
    static func runIfAsked(_ arguments: [String]) {
        func value(_ flag: String) -> String? {
            arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        if let light = arguments.contains("--light") ? NSAppearance.Name.aqua : arguments.contains("--dark") ? .darkAqua : nil {
            NSApplication.shared.appearance = NSAppearance(named: light)
        }
        if let folder = value("--snapshot") {
            snapshot(to: URL(fileURLWithPath: folder))
            exit(0)
        }
        if let what = value("--demo") { show(what, seconds: value("--seconds").flatMap(Double.init) ?? 8) }
    }

    private static func show(_ what: String, seconds: Double) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let words = what.split(separator: ":").map(String.init)
        let model = AppModel(sample: words.dropFirst().compactMap(AppModel.Sample.init).first ?? .running)
        model.pane = words.dropFirst().compactMap(Pane.init).first ?? .home
        let window: NSWindow
        if words.first == "panel" {
            window = NSPanel(contentRect: NSRect(origin: .zero, size: MenuPanel.size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            let view = NSHostingView(rootView: MenuPanel(model: model))
            view.sizingOptions = []
            window.contentView = MainWindow.onGlass(view, size: MenuPanel.size)
            window.center()
            window.orderFrontRegardless()
        } else {
            let main = MainWindow(model: model)
            main.show()
            window = NSApp.windows.first { $0.title == "Flatroom" } ?? NSWindow()
        }
        print("window", window.windowNumber)
        fflush(stdout)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
        withExtendedLifetime((model, window)) { app.run() }
        exit(0)
    }

    private static func snapshot(to folder: URL) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var views: [(String, AnyView, NSSize)] = []
        for sample in [AppModel.Sample.running, .bypass, .off, .waiting, .new, .call, .failed] {
            views.append(("panel-\(sample)", AnyView(MenuPanel(model: AppModel(sample: sample))), MenuPanel.size))
        }
        for (sample, panes) in [(AppModel.Sample.running, Pane.allCases), (.bypass, [.home]), (.off, [.home]), (.waiting, [.home]), (.new, [.home, .outputs])] {
            for pane in panes {
                let model = AppModel(sample: sample)
                model.pane = pane
                views.append(("window-\(pane)-\(sample)", AnyView(RootView(model: model)), MainWindow.size))
            }
        }
        for (name, status) in [("ready", Updater.Status.ready("1.0.0")), ("failed", .installFailed)] {
            let model = AppModel(sample: .running)
            model.pane = .settings
            model.updater?.pretend(status)
            views.append(("window-settings-update-\(name)", AnyView(RootView(model: model)), MainWindow.size))
        }
        views.append(("icon", AnyView(HStack(spacing: 20) {
            ForEach(StatusIcon.State.allCases, id: \.self) {
                Image(nsImage: StatusIcon.image($0)).renderingMode(.template).resizable().frame(width: 100, height: 52)
            }
        }.padding(20)), NSSize(width: 740, height: 92)))
        for (name, view, size) in views { draw(view, size, to: folder.appendingPathComponent("\(name).png")) }
    }

    private static func draw(_ view: AnyView, _ size: NSSize, to url: URL) {
        let frame = NSRect(origin: .zero, size: size)
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.frame = frame
        // Drawn, but never where anyone sees it.
        let window = OffscreenWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        if let bitmap = host.bitmapImageRepForCachingDisplay(in: frame) {
            host.cacheDisplay(in: frame, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
        }
        window.orderOut(nil)
    }
}

private final class OffscreenWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
