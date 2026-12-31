import SwiftUI

/// The correction at work: what it is doing in words, in figures and drawn live.
struct HomeView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.headline).font(.ui(.heading, .semibold)).lineLimit(1).truncationMode(.middle)
                        .accessibilityAddTraits(.isHeader)
                    Text(about).font(.ui(.control)).foregroundStyle(Color.quiet).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                ModeSwitch(model: model).fixedSize()
            }
            ForEach(model.notices) { NoticeLine(notice: $0) }
            if model.isRunning {
                figures
                plot("Spectrum", .spectrum, help: "Drawn as loud before as after, so what differs is the filter") {
                    legend("Before", .primary.opacity(0.42))
                    legend(model.mode == .bypass ? "After (bypass)" : "After", .primary)
                }
                plot("Correction", .correction, help: "What comes out of the filter against what goes in, over a few seconds. The filter's headroom is left out") {
                    legend("Added", .boost)
                    legend("Taken away", .cut)
                    legend("Filter L", .primary.opacity(0.5), dash: SpectrumPlotView.dashes[0])
                    legend("Filter R", .primary.opacity(0.5), dash: SpectrumPlotView.dashes[1])
                }
            } else {
                Spacer(minLength: 0)
                empty.frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
    }

    private var about: String {
        switch model.state {
        case .running: return [model.activeFilter, model.activeInfo?.kind].compactMap { $0 }.joined(separator: " · ")
        case .disabled: return "Apps play straight to the output, without latency"
        case .waiting: return "Flatroom starts on its own when an output with a filter is connected"
        case .starting: return "This takes a moment"
        case .failed: return "The log in Settings has the details"
        }
    }

    /// Nothing to draw: the one step that changes that.
    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "waveform.path.ecg").font(.system(size: TypeSize.heading.rawValue)).foregroundStyle(.tertiary)
            switch model.state {
            case .disabled:
                Button("Switch on") { model.setMode(.corrected) }.buttonStyle(.mainAction)
            case .waiting:
                Button(model.filters.isEmpty ? "Add a filter" : "Choose a filter") { model.pane = .outputs }.buttonStyle(.mainAction)
            case .failed:
                Button("Try again") {
                    model.setMode(.off)
                    model.setMode(.corrected)
                }.buttonStyle(.mainAction)
            case .starting, .running: EmptyView()
            }
        }
    }

    private var figures: some View {
        HStack(spacing: 0) {
            figure(model.sampleRate.map(FilterInfo.kilohertz) ?? "—", "kHz", "The output's sample rate")
            figure(model.latencyMs.map(String.init) ?? "—", "ms latency", "The delay the filter adds. Minimum-phase filters add far less")
            figure(model.activeInfo.map { FilterInfo.decibels($0.gainDB, unit: false) } ?? "—", "dB headroom",
                   "What the filter takes off everything so that its boosts don't clip")
            figure(model.peakDB.map { FilterInfo.decibels($0, unit: false) } ?? "—", "dB peak",
                   "The loudest the output has been since you opened this. At 0 it clips",
                   colour: model.isClipping ? .red : .primary)
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .card()
    }

    private func figure(_ value: String, _ unit: String, _ help: String, colour: Color = .primary) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(value).font(.ui(.title, .semibold)).monospacedDigit().foregroundStyle(colour)
            Text(unit).font(.ui(.small)).foregroundStyle(Color.quiet)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .help(help)
        .accessibilityElement(children: .combine)
    }

    private func plot(_ title: String, _ kind: SpectrumPlotView.Kind, help: String,
                      @ViewBuilder legend: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 12) {
                SectionLabel(title)
                Spacer(minLength: 0)
                legend()
            }
            SpectrumPlot(live: model.live, kind: kind).card().help(help)
        }
    }

    private func legend(_ name: String, _ colour: Color, dash: [CGFloat] = []) -> some View {
        HStack(spacing: 5) {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 1))
                path.addLine(to: CGPoint(x: 14, y: 1))
            }
            .stroke(colour, style: StrokeStyle(lineWidth: 2, dash: dash))
            .frame(width: 14, height: 2)
            Text(name).font(.ui(.small)).foregroundStyle(Color.quiet)
        }
    }
}
