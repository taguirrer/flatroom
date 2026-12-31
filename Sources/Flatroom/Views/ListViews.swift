import SwiftUI

/// Every output and its filter, and the filters there are.
struct OutputsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        PaneFrame(title: "Outputs", about: "A filter corrects the speakers and the room behind an output, so each output has its own.") {
            Card {
                ForEach(model.outputs) { OutputRow(model: model, output: $0) }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    SectionLabel("Filters")
                    Spacer(minLength: 0)
                    if model.isImporting { ProgressView().controlSize(.mini) }
                    if !model.filters.isEmpty {
                        Button("Show folder") { model.showFilters() }.buttonStyle(.action)
                        Button("Import…", action: model.importFilter).buttonStyle(.action).disabled(model.isImporting)
                    }
                }
                Card {
                    if model.filters.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Measure your room with a microphone and REW, or bring a filter you already have as WAV files.")
                                .font(.ui(.control)).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 8) {
                                Button("Import…", action: model.importFilter).buttonStyle(.mainAction).disabled(model.isImporting)
                                Button("How to measure", action: model.openGuide).buttonStyle(.action)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(model.filters) { filter in
                        Row("waveform.path", filter.name, filter.line, dot: filter.name == model.activeFilter ? model.stateColor : nil) {
                            Button("Show") { model.showFilters(filter.name) }.buttonStyle(.action)
                                .help("Show its folder in the Finder, with the chart of its response")
                                .accessibilityLabel("Show \(filter.name) in the Finder")
                        }
                    }
                }
            }
        }
    }
}

/// Which apps skip the correction.
struct AppsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        PaneFrame(title: "Apps", about: "What skips the correction, and its latency with it.") {
            ForEach(model.appNotices) { NoticeLine(notice: $0) }
            Card {
                Row("phone", "Calls", "Any app that listens and plays at once, while it does") {
                    SmallSwitch(name: "Calls play directly", isOn: Binding(get: { model.callsUncorrected }, set: model.setCallsUncorrected))
                }
                .help("In Teams, Zoom, Meet, WhatsApp or FaceTime the filter's latency would put the voice behind the picture and confuse the echo cancellation.")
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Always play directly")
                Card {
                    ForEach(model.apps) { app in
                        Row("app", icon: app.icon, app.name) {
                            SmallSwitch(name: "\(app.name) plays directly", isOn: Binding(get: { app.isDirect }, set: { model.setDirect(app, $0) }))
                        }
                    }
                }
                Text("For music-making apps, and for REW while you measure the room. An app shows up here once it has played something.")
                    .font(.ui(.small)).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        PaneFrame(title: "Settings", about: "Set once and forget.") {
            Card {
                Row("music.note", "Follow Apple Music's sample rate", "Switches the output to each track's own rate") {
                    SmallSwitch(name: "Follow Apple Music's sample rate", isOn: Binding(get: { model.autoSampleRate }, set: model.setAutoSampleRate))
                }
                .help("So that macOS doesn't convert it. Left alone while an app that always plays directly is open, since it sets the rate itself.")
                Row("speaker.wave.2", "Volume keys", model.hasVolumeKeys ? "They move Flatroom's volume while it corrects the system output"
                                                                        : "They need the Accessibility permission") {
                    if model.hasVolumeKeys {
                        Image(systemName: "checkmark").font(.ui(.small, .semibold)).foregroundStyle(.green).accessibilityLabel("Working")
                    } else {
                        Button("Allow…", action: model.openAccessibilitySettings).buttonStyle(.action)
                    }
                }
                .help("Hold ⌥⇧ for smaller steps.")
            }
            Card {
                Row("power", "Open at login") {
                    SmallSwitch(name: "Open at login", isOn: Binding(get: { model.opensAtLogin }, set: model.setOpensAtLogin))
                }
            }
            if let updater = model.updater { UpdateCard(updater: updater) }
            Card {
                Row("doc.text", "Log", "What Flatroom has done, for when something goes wrong") {
                    Button("Open", action: model.openLog).buttonStyle(.action)
                }
                if model.updater == nil {
                    Row("info.circle", "Version \(Updater.version)") { EmptyView() }
                }
            }
        }
    }
}

/// Only in an app that was downloaded: one built from source is updated by building it again.
private struct UpdateCard: View {
    @ObservedObject var updater: Updater

    var body: some View {
        Card {
            Row("arrow.triangle.2.circlepath", "Update automatically", "Looks once a day and installs when nothing is playing") {
                SmallSwitch(name: "Update automatically", isOn: Binding(get: { updater.isAutomatic }, set: updater.setAutomatic))
            }
            .help("Installing restarts Flatroom, which leaves the sound uncorrected for a moment. Off, Flatroom never uses the network unless you check yourself.")
            Row("info.circle", "Version \(Updater.version)", updater.line, dot: dot) {
                if case .ready = updater.status {
                    Button("Install now", action: updater.installNow).buttonStyle(.action)
                } else {
                    Button("Check now", action: updater.checkNow).buttonStyle(.action).disabled(isBusy)
                }
            }
        }
    }

    private var isBusy: Bool {
        switch updater.status {
        case .downloading, .installing: return true
        default: return false
        }
    }

    private var dot: Color? {
        switch updater.status {
        case .ready, .updated: return .green
        case .checkFailed, .cannotReplaceItself: return .orange
        case .installFailed: return .red
        default: return nil
        }
    }
}
