import AppKit
import SwiftUI

/// The app's one window. Flatroom lives in the menu bar; while the window is open it is an app
/// like the rest, with its menus at the top and its icon in the Dock.
final class MainWindow: NSObject, NSWindowDelegate {
    static let size = NSSize(width: 860, height: 600)

    private let model: AppModel
    private let onChange: () -> Void
    private var window: NSWindow?

    /// - Parameter onChange: the window was shown, hidden or covered.
    init(model: AppModel, onChange: @escaping () -> Void = {}) {
        self.model = model
        self.onChange = onChange
    }

    var isVisible: Bool { window?.isVisible ?? false }
    /// Whether any of it can be seen: not when it is minimised or behind other windows.
    var isInSight: Bool { isVisible && window?.occlusionState.contains(.visible) == true }

    func show(_ pane: Pane? = nil) {
        if let pane { model.pane = pane }
        if window == nil { window = makeWindow() }
        guard NSApp.isActive, NSApp.activationPolicy() != .regular else { return bringForward() }
        // Already active, from the panel, macOS would leave the previous app's menus at the top:
        // it only changes them when another app becomes active. So step back first.
        NSApp.hide(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.bringForward() }
    }

    private func bringForward() {
        NSApp.setActivationPolicy(.regular)
        NSApp.unhide(nil)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        onChange()
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Flatroom"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 760, height: 480)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = Self.onGlass(NSHostingView(rootView: RootView(model: model)), size: Self.size)
        // On glass the window works out Tab's order only once: rows added later would be left out.
        window.autorecalculatesKeyViewLoop = true
        window.center()
        window.setFrameAutosaveName("Main")
        window.delegate = self
        return window
    }

    /// Liquid Glass where the system has it, the older blur where it doesn't.
    static func onGlass(_ content: NSView, size: NSSize) -> NSView {
        let frame = NSRect(origin: .zero, size: size)
        content.frame = frame
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: frame)
            glass.contentView = content
            return glass
        }
        let blur = NSVisualEffectView(frame: frame)
        blur.material = .underWindowBackground
        blur.blendingMode = .behindWindow
        blur.state = .active
        content.autoresizingMask = [.width, .height]
        blur.addSubview(content)
        return blur
    }

    func windowDidChangeOcclusionState(_ notification: Notification) { onChange() }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // Still visible while it closes.
        DispatchQueue.main.async { [weak self] in self?.onChange() }
    }
}
