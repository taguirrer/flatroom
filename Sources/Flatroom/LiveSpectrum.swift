import AppKit
import AudioEngine
import SwiftUI

/// The correction at work, read 30 times a second while someone is looking: the spectrum going
/// into the filter and coming out of it, and the difference between the two next to the filter's
/// own response. The audio thread only copies samples for it while the panel or Home is open.
///
/// All curves are shown without the filter's headroom, the few decibels it takes off everything
/// so that its boosts don't clip: with it, they would all sit below zero and nothing would say
/// where the filter adds and where it takes away.
final class LiveSpectrum {
    enum Watcher { case panel, window }

    private(set) var frequencies: [Double] = []
    private(set) var input: [Float] = []
    private(set) var output: [Float] = []
    private(set) var correction: [Float?] = []
    /// Filter response per channel (L, R).
    private(set) var targets: [[Float]] = []
    private(set) var hasSignal = false
    private(set) var isBypassed = false
    /// The top of the spectrum's scale, which follows the music's level slowly.
    private(set) var top: Float = -10
    /// Why there is nothing to draw.
    private(set) var message: String?
    /// Running, but the filter has no version for this sample rate.
    var hasNoFilter: Bool { controller.map { $0.isRunning && $0.engine == nil } ?? false }

    private let controller: CorrectionController?
    private var watchers: Set<Watcher> = []
    private var timer: Timer?
    private var engine: ConvolutionEngine?
    private var analyzer: SpectrumAnalyzer?
    private let plots = NSHashTable<SpectrumPlotView>.weakObjects()

    init(controller: CorrectionController?) {
        self.controller = controller
    }

    func add(_ plot: SpectrumPlotView) { plots.add(plot) }

    func watch(_ watcher: Watcher, _ isWatching: Bool) {
        if isWatching { watchers.insert(watcher) } else { watchers.remove(watcher) }
        guard controller != nil else { return }
        if watchers.isEmpty {
            timer?.invalidate()
            timer = nil
            engine?.probe.isEnabled = false
            engine = nil
            analyzer = nil
        } else if timer == nil {
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
            tick()
        }
    }

    private func tick() {
        guard let controller else { return }
        // The engine changes whenever the tap restarts (new device, rate or filter).
        if controller.engine !== engine {
            engine?.probe.isEnabled = false
            engine = controller.engine
            analyzer = nil
            (input, output, correction, targets, hasSignal, top) = ([], [], [], [], false, -10)
            if let engine {
                let analyzer = SpectrumAnalyzer(sampleRate: engine.filter.sampleRate)
                self.analyzer = analyzer
                frequencies = analyzer.frequencies
                targets = engine.filter.channels.prefix(2).map { channel in
                    SpectrumAnalyzer.magnitudeResponse(channel, sampleRate: engine.filter.sampleRate, at: analyzer.frequencies)
                        .map { $0 - engine.filter.gainDB }
                }
                engine.probe.isEnabled = true
            }
        }
        if controller.isRunning, let engine, let analyzer {
            analyzer.update(from: engine.probe)
            let headroom = engine.filter.gainDB
            input = analyzer.inputDB
            output = analyzer.outputDB.map { $0 - headroom }
            correction = analyzer.correctionDB.map { $0.map { $0 - headroom } }
            (hasSignal, isBypassed, message) = (analyzer.hasSignal, controller.bypass, nil)
            follow()
        } else {
            message = switch controller.state {
            case .disabled: "Apps play straight to the output"
            case .starting: "Starting…"
            case .running: "No filter for this sample rate"
            case .waiting, .failed: "Nothing is being corrected"
            }
        }
        for plot in plots.allObjects where plot.window?.isVisible == true { plot.needsDisplay = true }
    }

    private func follow() {
        guard let loudest = (input + output).max(), loudest > -150 else { return }
        let target = min(20, ((loudest + 6) / 10).rounded(.up) * 10)
        top += (target - top) * (target > top ? 0.3 : 0.02)
    }

    /// Something that looks like music through a filter, for the demo and the screenshots.
    func pretend(playing: Bool, bypassed: Bool) {
        guard playing else { return message = "Nothing is being corrected" }
        frequencies = (0..<240).map { 20 * pow(1000, Double($0) / 239) }
        func bell(_ f: Double, _ centre: Double, _ width: Double, _ gain: Double) -> Double {
            gain * exp(-pow(log2(f / centre) / width, 2))
        }
        func response(_ f: Double, _ side: Double) -> Double {
            bell(f, 28, 0.5, 4 + side) + bell(f, 47, 0.22, -9 + side) + bell(f, 78, 0.3, 5 - side) + bell(f, 125 + 9 * side, 0.2, -7)
                + bell(f, 210, 0.35, 3.5 + side) + bell(f, 420, 0.6, -2.5) + bell(f, 2600, 1, 1.5 - side) + bell(f, 9000, 1.2, -2 + side)
        }
        targets = [0.6, -0.6].map { side in frequencies.map { Float(response($0, side)) } }
        let music = frequencies.enumerated().map { i, f in
            -24 - 3.4 * log2(f / 60) * (f > 60 ? 1 : -1.6) + 2.4 * sin(Double(i) * 0.55) + 1.7 * sin(Double(i) * 1.31)
        }
        input = music.map { Float($0) }
        correction = frequencies.enumerated().map { i, f in bypassed ? 0 : Float(response(f, 0) + 0.25 * sin(Double(i) * 0.9)) }
        output = zip(input, correction).map { $0 + ($1 ?? 0) }
        (hasSignal, isBypassed, top) = (true, bypassed, -10)
    }
}

/// One plot over log frequency: the spectrum before and after, or the correction applied.
final class SpectrumPlotView: NSView {
    enum Kind { case spectrum, correction }

    private let live: LiveSpectrum
    private let kind: Kind
    /// In the panel: the curve and a few frequencies, without the scale in decibels.
    private let isSmall: Bool

    private static let spectrumSpan: Float = 60
    static let dashes: [[CGFloat]] = [[5, 3], [1.5, 2.5]]
    private static let ticks: [(Double, String)] = [
        (20, "20"), (50, "50"), (100, "100"), (200, "200"), (500, "500"),
        (1000, "1k"), (2000, "2k"), (5000, "5k"), (10000, "10k"), (20000, "20k"),
    ]
    private static let fewTicks: Set<Double> = [50, 200, 1000, 5000]

    init(live: LiveSpectrum, kind: Kind, isSmall: Bool) {
        (self.live, self.kind, self.isSmall) = (live, kind, isSmall)
        super.init(frame: .zero)
        live.add(self)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(kind == .spectrum ? "Live spectrum before and after the filter" : "Correction being applied, by frequency")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        if let message = live.message { return drawCentered(message, in: bounds) }
        guard live.frequencies.count > 1 else { return }
        let area = isSmall ? NSRect(x: 0, y: 6, width: bounds.width, height: bounds.height - 24)
            : NSRect(x: 40, y: 10, width: bounds.width - 54, height: bounds.height - 32)
        guard area.width > 40, area.height > 20 else { return }
        switch kind {
        case .spectrum: drawSpectrum(in: area)
        case .correction: drawCorrection(in: area)
        }
    }

    private func drawSpectrum(in area: NSRect) {
        let hi = live.top, lo = hi - Self.spectrumSpan
        drawGrid(in: area, lo: lo, hi: hi, step: area.height < 130 ? 20 : 10)
        guard live.hasSignal else { return drawCentered("No audio playing", in: area) }
        if let after = curve(live.output.map(Optional.some), in: area, lo: lo, hi: hi) {
            fill(after, to: area.maxY, in: area, with: .labelColor.withAlphaComponent(0.09))
            stroke(curve(live.input.map(Optional.some), in: area, lo: lo, hi: hi), .labelColor.withAlphaComponent(0.42), 1, in: area)
            stroke(after, .labelColor, 1.6, in: area)
        }
    }

    /// What the filter adds is amber and what it takes away blue, each with a little light round
    /// the line; the filter's own response is dashed behind.
    private func drawCorrection(in area: NSRect) {
        let (lo, hi) = Self.range(of: live.targets)
        let zero = y(0, in: area, lo: lo, hi: hi)
        if isSmall {
            drawFrequencies(in: area, Self.ticks.filter { Self.fewTicks.contains($0.0) })
        } else {
            drawGrid(in: area, lo: lo, hi: hi, step: [1, 2, 3, 6, 10, 20].first { (hi - lo) / $0 <= 6 } ?? 30)
        }
        let line = NSBezierPath()
        line.move(to: NSPoint(x: area.minX, y: zero.rounded() + 0.5))
        line.line(to: NSPoint(x: area.maxX, y: zero.rounded() + 0.5))
        stroke(line, .labelColor.withAlphaComponent(0.22), 1, in: area)
        for (target, dash) in zip(live.targets, Self.dashes) {
            stroke(curve(target.map(Optional.some), in: area, lo: lo, hi: hi), .labelColor.withAlphaComponent(0.45), 1, dash: dash, in: area)
        }
        guard let applied = curve(live.correction, in: area, lo: lo, hi: hi) else {
            return isSmall ? () : drawCentered("Play something to see it here", in: area)
        }
        // Bypassed, nothing is added or taken away: a plain line, near zero.
        if live.isBypassed { return stroke(applied, .labelColor, 1.8, in: area) }
        let above = NSRect(x: area.minX, y: area.minY, width: area.width, height: max(0, zero - area.minY))
        let below = NSRect(x: area.minX, y: zero, width: area.width, height: max(0, area.maxY - zero))
        for (part, colour) in [(above, NSColor.boost), (below, .cut)] where part.height > 0 {
            fill(applied, to: zero, in: part, with: colour.withAlphaComponent(0.14))
            for (width, alpha) in [(7, 0.08), (4.5, 0.12), (1.8, 1)] {
                stroke(applied, colour.withAlphaComponent(alpha), width, in: part)
            }
        }
    }

    /// The scale that holds the filter's response and zero, in steps of 3 dB, 18 dB tall at least.
    private static func range(of targets: [[Float]]) -> (lo: Float, hi: Float) {
        // Below 30 Hz and over 18 kHz many filters fall away; that isn't worth the whole scale.
        let values = targets.flatMap { $0 }.map { max($0, -24) }
        guard let low = values.min(), let high = values.max() else { return (-12, 12) }
        let lo = min(low, 0), hi = max(high, 0), middle = (lo + hi) / 2, half = max((hi - lo) / 2 + 1.5, 9)
        return (((middle - half) / 3).rounded(.down) * 3, ((middle + half) / 3).rounded(.up) * 3)
    }

    // MARK: Drawing helpers

    private func x(_ frequency: Double, in area: NSRect) -> CGFloat {
        let lo = log(live.frequencies.first!), hi = log(live.frequencies.last!)
        return area.minX + CGFloat((log(frequency) - lo) / (hi - lo)) * area.width
    }

    private func y(_ db: Float, in area: NSRect, lo: Float, hi: Float) -> CGFloat {
        area.maxY - CGFloat((db - lo) / (hi - lo)) * area.height
    }

    private static let labels: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: TypeSize.mini.rawValue, weight: .regular),
        .foregroundColor: NSColor.quiet,
    ]

    private func drawGrid(in area: NSRect, lo: Float, hi: Float, step: Float) {
        drawFrequencies(in: area, Self.ticks)
        let path = NSBezierPath()
        var level = (lo / step).rounded(.up) * step
        while level <= hi + 0.001 {
            let at = y(level, in: area, lo: lo, hi: hi).rounded() + 0.5
            path.move(to: NSPoint(x: area.minX, y: at))
            path.line(to: NSPoint(x: area.maxX, y: at))
            let sign = level < -0.5 ? "−" : kind == .correction && level > 0.5 ? "+" : ""
            let text = NSAttributedString(string: sign + String(format: "%.0f", abs(level)), attributes: Self.labels)
            text.draw(at: NSPoint(x: area.minX - text.size().width - 7, y: at - text.size().height / 2))
            level += step
        }
        NSColor.labelColor.withAlphaComponent(0.07).setStroke()
        path.stroke()
    }

    private func drawFrequencies(in area: NSRect, _ ticks: [(Double, String)]) {
        let path = NSBezierPath()
        for (frequency, label) in ticks where frequency <= live.frequencies.last! * 1.001 {
            let at = x(frequency, in: area).rounded() + 0.5
            path.move(to: NSPoint(x: at, y: area.minY))
            path.line(to: NSPoint(x: at, y: area.maxY))
            let text = NSAttributedString(string: label, attributes: Self.labels)
            text.draw(at: NSPoint(x: at - text.size().width / 2, y: area.maxY + 4))
        }
        NSColor.labelColor.withAlphaComponent(0.07).setStroke()
        path.stroke()
    }

    /// A curve with gaps where a value is nil; nil if there is nothing in it.
    private func curve(_ values: [Float?], in area: NSRect, lo: Float, hi: Float) -> NSBezierPath? {
        guard values.count == live.frequencies.count else { return nil }
        let path = NSBezierPath()
        path.lineJoinStyle = .round
        var isDrawing = false
        for (frequency, value) in zip(live.frequencies, values) {
            guard let value else { isDrawing = false; continue }
            let point = NSPoint(x: x(frequency, in: area), y: y(value, in: area, lo: lo, hi: hi))
            if isDrawing { path.line(to: point) } else { path.move(to: point) }
            isDrawing = true
        }
        return path.isEmpty ? nil : path
    }

    private func stroke(_ path: NSBezierPath?, _ colour: NSColor, _ width: CGFloat, dash: [CGFloat]? = nil, in part: NSRect) {
        guard let path = path?.copy() as? NSBezierPath else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(rect: part).addClip()
        path.lineWidth = width
        if let dash { path.setLineDash(dash, count: dash.count, phase: 0) }
        colour.setStroke()
        path.stroke()
    }

    /// Fills between a curve and a level, each unbroken stretch of it on its own.
    private func fill(_ path: NSBezierPath, to level: CGFloat, in part: NSRect, with colour: NSColor) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(rect: part).addClip()
        let shape = NSBezierPath()
        var first: NSPoint?, last = NSPoint.zero
        func close() {
            guard let start = first else { return }
            shape.line(to: NSPoint(x: last.x, y: level))
            shape.line(to: NSPoint(x: start.x, y: level))
            shape.close()
        }
        var points = [NSPoint](repeating: .zero, count: 3)
        for index in 0..<path.elementCount {
            let element = path.element(at: index, associatedPoints: &points)
            if element == .moveTo {
                close()
                first = points[0]
                shape.move(to: points[0])
            } else {
                shape.line(to: points[0])
            }
            last = points[0]
        }
        close()
        colour.setFill()
        shape.fill()
    }

    private func drawCentered(_ message: String, in area: NSRect) {
        let text = NSAttributedString(string: message, attributes: [
            .font: NSFont.systemFont(ofSize: TypeSize.control.rawValue), .foregroundColor: NSColor.quiet,
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2))
    }
}

/// `SpectrumPlotView` in SwiftUI. It redraws itself; SwiftUI only places it.
struct SpectrumPlot: NSViewRepresentable {
    let live: LiveSpectrum
    let kind: SpectrumPlotView.Kind
    var isSmall = false

    func makeNSView(context: Context) -> SpectrumPlotView { SpectrumPlotView(live: live, kind: kind, isSmall: isSmall) }
    func updateNSView(_ view: SpectrumPlotView, context: Context) { view.needsDisplay = true }
}
