import SwiftUI

enum Pane: String, CaseIterable, Identifiable {
    case home, outputs, apps, settings

    var id: String { rawValue }

    var name: String {
        switch self {
        case .home: return "Home"
        case .outputs: return "Outputs"
        case .apps: return "Apps"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "waveform.path.ecg"
        case .outputs: return "hifispeaker"
        case .apps: return "square.grid.2x2"
        case .settings: return "gearshape"
        }
    }
}

/// The window, on one sheet of glass: a sidebar lying on it, and the chosen pane on a nearly
/// opaque panel set into it. The glass is for the frame, not for reading through.
struct RootView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(model: model).frame(width: 176)
            pane
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(nsColor: .windowBackgroundColor).opacity(0.92))
                .clipShape(RoundedRectangle(cornerRadius: Radius.pane, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.pane, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5))
                .padding([.top, .trailing, .bottom], 7)
        }
        .font(.ui(.body))
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.55))
        .ignoresSafeArea()
    }

    @ViewBuilder private var pane: some View {
        switch model.pane {
        case .home: HomeView(model: model)
        case .outputs: OutputsView(model: model)
        case .apps: AppsView(model: model)
        case .settings: SettingsView(model: model)
        }
    }
}

private struct Sidebar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                Image(nsImage: StatusIcon.image(.correcting)).renderingMode(.template).accessibilityHidden(true)
                Text("Flatroom").font(.ui(.title, .semibold))
            }
            .padding(.horizontal, 9)
            .padding(.bottom, 14)
            ForEach([Pane.home, .outputs, .apps]) { item($0) }
            Spacer(minLength: 10)
            HStack(spacing: 6) {
                StateDot(color: model.stateColor)
                Text(foot).font(.ui(.small)).monospacedDigit().foregroundStyle(Color.quiet).lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
            .help(model.statusLine)
            item(.settings)
        }
        .padding(.top, 46)  // below the window's buttons
        .padding(.horizontal, 8)
        .padding(.bottom, 10)
    }

    private var foot: String {
        guard let device = model.runningDevice, let rate = model.sampleRate else { return model.headline }
        return "\(device) · \(FilterInfo.kilohertz(rate)) kHz"
    }

    private func item(_ pane: Pane) -> some View {
        let chosen = model.pane == pane
        return Button { model.pane = pane } label: {
            HStack(spacing: 9) {
                Image(systemName: pane.symbol).font(.ui(.body)).frame(width: 18)
                Text(pane.name)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(Color.primary.opacity(chosen ? 0.09 : 0), in: RoundedRectangle(cornerRadius: Radius.pane, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fontWeight(chosen ? .medium : .regular)
        .foregroundStyle(chosen ? Color.primary : Color.quiet)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
