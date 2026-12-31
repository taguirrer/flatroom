import AppKit
import SwiftUI

/// A round button of Liquid Glass holding one symbol; its name is in the tooltip.
struct GlassIconButton: View {
    let symbol: String
    let help: String
    var size: CGFloat = 32
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .medium))
                .foregroundStyle(Color.primary)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassCapsule(interactive: true)
        // Lit from within while the pointer is on it, as the system's glass controls are.
        .overlay(Circle().fill(Color.white.opacity(hovering ? 0.08 : 0)).allowsHitTesting(false))
        .scaleEffect(hovering && !reduceMotion ? 1.05 : 1)
        .onHover { inside in
            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(duration: 0.28, bounce: 0.25)) { hovering = inside }
        }
        .help(help)
        .accessibilityLabel(help)
    }
}

extension View {
    /// A capsule of Liquid Glass behind the view; a faint capsule before macOS 26.
    @ViewBuilder func glassCapsule(interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: Capsule())
        } else {
            background(Color.primary.opacity(0.09), in: Capsule())
        }
    }

    /// A faint rounded panel with a hairline edge, for a list, a plot or a group of figures.
    func card() -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.04), in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5))
    }
}

/// Rows on a card, with a hairline between them however many it is given.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        _VariadicView.Tree(Rows()) { content }.card()
    }

    private struct Rows: _VariadicView_MultiViewRoot {
        func body(children: _VariadicView.Children) -> some View {
            VStack(spacing: 0) {
                ForEach(children) { child in
                    child
                    if child.id != children.last?.id { Divider().opacity(0.45).padding(.leading, 41) }
                }
            }
        }
    }
}

/// One line of a card: a glyph (or an app's icon), a name, a line of small print, and a control.
struct Row<Control: View>: View {
    private let symbol: String
    private let icon: NSImage?
    private let title: String
    private let detail: String?
    private let dot: Color?
    private let control: Control

    init(_ symbol: String = "", icon: NSImage? = nil, _ title: String, _ detail: String? = nil, dot: Color? = nil,
         @ViewBuilder control: () -> Control) {
        self.symbol = symbol
        self.icon = icon
        self.title = title
        self.detail = detail
        self.dot = dot
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 9) {
            Group {
                if let icon {
                    Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                } else {
                    Image(systemName: symbol).font(.ui(.body)).foregroundStyle(Color.quiet)
                }
            }
            .frame(width: 20)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.ui(.body)).lineLimit(1).truncationMode(.middle)
                if let detail {
                    HStack(spacing: 4) {
                        if let dot { StateDot(color: dot, size: 5) }
                        Text(detail).font(.ui(.small)).monospacedDigit().foregroundStyle(Color.quiet).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 6)
            HStack(spacing: 6) { control }.fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: detail == nil ? 38 : 44)
        .contentShape(Rectangle())
    }
}

struct StateDot: View {
    let color: Color
    var size: CGFloat = 6

    var body: some View {
        Circle().fill(color).frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// A row of choices in a capsule, the chosen one a drop of Liquid Glass.
struct Segmented<Value: Hashable>: View {
    let options: [(value: Value, title: String, help: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 1) {
            ForEach(options, id: \.value) { option in
                let chosen = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.title)
                        .font(.ui(.control, chosen ? .semibold : .regular))
                        .foregroundStyle(chosen ? Color.primary : Color.quiet)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background { if chosen { thumb } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(option.help)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.06), in: Capsule())
        .animation(.easeOut(duration: 0.12), value: selection)
    }

    @ViewBuilder private var thumb: some View {
        if #available(macOS 26.0, *) {
            Capsule().fill(Color.clear).glassEffect(.regular, in: Capsule())
        } else {
            Capsule().fill(Color.raised).shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
        }
    }
}

/// A pop-up menu that is only its value and a pair of chevrons.
struct ValueMenu<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    /// What the menu is for, which only VoiceOver needs to be told.
    let name: String
    var width: CGFloat = 150
    @Binding var selection: Value

    var body: some View {
        Menu {
            ForEach(options, id: \.value) { option in
                Button { selection = option.value } label: {
                    if option.value == selection { Label(option.title, systemImage: "checkmark") } else { Text(option.title) }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(title).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.up.chevron.down").font(.ui(.mini, .medium)).foregroundStyle(Color.quiet)
            }
            .font(.ui(.control))
            .frame(height: Metrics.control)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(maxWidth: width, alignment: .trailing)
        .help(title)
        .accessibilityLabel(name)
        .accessibilityValue(title)
    }

    private var title: String { options.first { $0.value == selection }?.title ?? "—" }
}

/// The switch at its smallest.
struct SmallSwitch: View {
    let name: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(name, isOn: $isOn).toggleStyle(.switch).controlSize(.mini).labelsHidden()
    }
}

/// A small-caps heading over a card.
struct SectionLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.ui(.small, .semibold))
            .kerning(0.4)
            .foregroundStyle(Color.quiet)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A line that only shows when something needs saying.
struct NoticeLine: View {
    let notice: AppModel.Notice

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            StateDot(color: notice.color).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1.5 }
            Text(notice.text)
                .font(.ui(.small))
                .foregroundStyle(Color.quiet)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A pane's heading, a line about what it is for, and its cards.
struct PaneFrame<Content: View>: View {
    let title: String
    let about: String
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.ui(.heading, .semibold)).accessibilityAddTraits(.isHeader)
                    Text(about).font(.ui(.control)).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
                }
                content
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
