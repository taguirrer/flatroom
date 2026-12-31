import SwiftUI

/// What a click on the menu bar icon opens: whether the correction is on, what it is doing right
/// now, the volume, and the outputs that matter. The state is in the icon above, so a line of
/// text only shows when something is off; everything set once and forgotten is in the window.
struct MenuPanel: View {
    @ObservedObject var model: AppModel
    var openWindow: () -> Void = {}

    static let size = NSSize(width: 340, height: 334)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ModeSwitch(model: model)
                Spacer(minLength: 0)
                GlassIconButton(symbol: "macwindow", help: "Open Flatroom", action: openWindow)
            }
            ForEach(model.notices) { NoticeLine(notice: $0) }
            SpectrumPlot(live: model.live, kind: .correction, isSmall: true)
                .frame(maxHeight: .infinity)
                .card()
                .help("What the filter is doing to this sound: amber is added, blue is taken away")
            Card {
                VolumeRow(model: model)
                ForEach(shownOutputs) { OutputRow(model: model, output: $0, isSmall: true) }
            }
        }
        .padding(12)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .font(.ui(.control))
    }

    /// The system's output, and the one being corrected if it is another.
    private var shownOutputs: [AppModel.Output] {
        model.outputs.filter { $0.isSystem || $0.isCorrected }.sorted { $0.isCorrected && !$1.isCorrected }
    }
}

/// Corrected, bypass or off: one choice of three, where there were two switches of which one
/// only counted with the other on.
struct ModeSwitch: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Segmented(options: [(.corrected, "Corrected", "Through the filter"),
                            (.bypass, "Bypass", "Without the filter, as loud as with it, to compare"),
                            (.off, "Off", "Straight to the output, without Flatroom or its latency")],
                  selection: Binding(get: { model.mode }, set: model.setMode))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Correction")
    }
}

/// The volume Flatroom applies after the filter. The speaker mutes.
struct VolumeRow: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 9) {
            Button(action: model.toggleMute) {
                Image(systemName: symbol)
                    .font(.ui(.body))
                    .foregroundStyle(Color.quiet)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(model.muted ? "Unmute" : "Mute")
            .accessibilityLabel(model.muted ? "Unmute" : "Mute")
            Slider(value: Binding(get: { model.muted ? 0 : Double(model.volume) }, set: { model.setVolume(Float($0)) }))
                .controlSize(.small)
                .accessibilityLabel("Volume")
                .accessibilityValue(model.volumeLine)
            Text(model.volumeLine)
                .font(.ui(.small))
                .monospacedDigit()
                .foregroundStyle(Color.quiet)
                .frame(width: 42, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        // It only acts on what goes through Flatroom.
        .disabled(!model.isRunning)
        .opacity(model.isRunning ? 1 : 0.45)
    }

    private var symbol: String {
        switch model.muted ? 0 : model.volume {
        case 0: return "speaker.slash.fill"
        case ..<0.34: return "speaker.wave.1.fill"
        case ..<0.67: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }
}

/// An output and the filter it plays through.
struct OutputRow: View {
    @ObservedObject var model: AppModel
    let output: AppModel.Output
    /// In the panel, where a long filter name gets cut, and the menu bar already has the rate.
    var isSmall = false

    var body: some View {
        Row(output.isCorrected ? "hifispeaker.fill" : "hifispeaker", output.name, detail, dot: dot) {
            ValueMenu(options: options, name: "Filter for \(output.name)", width: isSmall ? 110 : 230,
                      selection: Binding(get: { output.filter }, set: { model.setFilter($0, for: output.uid) }))
        }
    }

    private var options: [(value: String?, title: String)] {
        var names = model.filters.map(\.name)
        if let filter = output.filter, isMissing { names.append(filter) }
        return [(nil, "No filter")] + names.map { ($0, $0) }
    }

    /// Its filter's folder was deleted or renamed.
    private var isMissing: Bool {
        output.filter.map { name in !model.filters.contains { $0.name == name } } ?? false
    }

    private var dot: Color? { isMissing ? .orange : output.isCorrected ? model.stateColor : nil }

    private var detail: String? {
        if isMissing { return "Its filter is gone" }
        if output.isCorrected, let rate = model.sampleRate, let latency = model.latencyMs {
            return [model.activeInfo?.kind, isSmall ? nil : "\(FilterInfo.kilohertz(rate)) kHz", "\(latency) ms"]
                .compactMap { $0 }.joined(separator: " · ")
        }
        return output.isSystem ? "System output" : nil
    }
}
