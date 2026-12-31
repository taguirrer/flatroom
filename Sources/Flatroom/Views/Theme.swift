import AppKit
import SwiftUI

// Flatroom shares its look with Musita, the author's other menu bar app: the sizes, corners,
// greys and controls here are Musita's. docs/design.md says why each one is as it is.

/// The sizes text comes in, and nothing between them.
enum TypeSize: CGFloat {
    /// Only for glyphs beside words, and the scales of the plots.
    case mini = 10
    /// Small print: a row's second line, legends, headings over a list.
    case small = 11
    /// What is written on a control.
    case control = 12
    case body = 13
    case title = 15
    case heading = 22
}

extension Font {
    static func ui(_ size: TypeSize, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size.rawValue, weight: weight)
    }
}

/// How round corners are. What isn't one of these is a capsule or a circle.
enum Radius {
    static let small: CGFloat = 5
    /// The pane set into the window, and the chosen row of the sidebar.
    static let pane: CGFloat = 8
    static let card: CGFloat = 10
}

enum Metrics {
    /// The height of buttons, menus and switches of a few choices.
    static let control: CGFloat = 22
}

extension NSColor {
    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.isDark ? dark : light }
    }

    /// Secondary text. The system's own grey is made for opaque windows: on glass it falls to
    /// 3 to 1, and small text needs 4.5. Solid with Increase Contrast.
    static let quiet = NSColor(name: nil) { appearance in
        let dark = appearance.isDark
        if NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast { return dark ? .white : .black }
        return NSColor(white: dark ? 1 : 0, alpha: dark ? 0.74 : 0.67)
    }

    /// The two colours of the light in the app's icon, amber above and blue below. In the plots
    /// they mean what the filter adds and what it takes away; nothing else is drawn in them.
    static let boost = dynamic(light: NSColor(srgbRed: 0.80, green: 0.42, blue: 0.02, alpha: 1),
                               dark: NSColor(srgbRed: 1, green: 0.66, blue: 0.28, alpha: 1))
    static let cut = dynamic(light: NSColor(srgbRed: 0, green: 0.47, blue: 0.80, alpha: 1),
                             dark: NSColor(srgbRed: 0.30, green: 0.75, blue: 1, alpha: 1))
}

extension NSAppearance {
    var isDark: Bool {
        bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
            .map { $0 == .darkAqua || $0 == .vibrantDark } ?? false
    }
}

extension Color {
    static let quiet = Color(nsColor: .quiet)
    static let boost = Color(nsColor: .boost)
    static let cut = Color(nsColor: .cut)
    /// The chosen one of a few, lifted off its track.
    static let raised = Color(nsColor: .dynamic(light: NSColor(white: 1, alpha: 0.95), dark: NSColor(white: 1, alpha: 0.24)))
}

/// The one button for doing something: a grey capsule, or in the accent colour when it is the
/// step the user is waiting on.
struct ActionButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(.control, .medium))
            .lineLimit(1)
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .padding(.horizontal, 10)
            .frame(height: Metrics.control)
            .background(prominent ? Color.accentColor.opacity(configuration.isPressed ? 0.75 : 1)
                            : Color.primary.opacity(configuration.isPressed ? 0.16 : 0.08), in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.4)
    }
}

extension ButtonStyle where Self == ActionButtonStyle {
    static var action: ActionButtonStyle { ActionButtonStyle() }
    static var mainAction: ActionButtonStyle { ActionButtonStyle(prominent: true) }
}
