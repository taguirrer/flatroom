// Draws Flatroom's icon: `swift scripts/make-icon.swift <folder>` writes AppIcon-1024.png, a
// sheet showing it at the sizes macOS uses on a light and a dark ground, and AppIcon.iconset.
// The app's icon is built from that last one:
//
//     swift scripts/make-icon.swift build/icon
//     iconutil -c icns build/icon/AppIcon.iconset -o Resources/AppIcon.icns
//
// It is a sibling of Musita's: the same graphite body, pill of clear glass, and light, amber
// above and blue below. In the pill, instead of a voice, a room's response that swings and then
// settles flat: the same curve as the menu bar icon (`StatusIcon`).
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let colors = CGColorSpace(name: CGColorSpace.sRGB)!

func gradient(_ stops: [(CGFloat, NSColor)]) -> CGGradient {
    CGGradient(colorsSpace: colors, colors: stops.map { $0.1.cgColor } as CFArray, locations: stops.map { $0.0 })!
}

func paint(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) -> NSColor {
    NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

func bitmap(_ width: Int, _ height: Int, draw: (CGContext) -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    draw(context.cgContext)
    context.flushGraphics()
    return rep
}

/// The response, and how much light it gives.
struct Curve {
    var width: Double, height: Double, line: Double
    /// How far the light reaches from the line.
    var reach: Double
    var hasPill: Bool

    static let whole = Curve(width: 520, height: 150, line: 34, reach: 62, hasPill: true)
    /// What 32 and 16 pixels can hold: a thicker line, and no pill.
    static let small = Curve(width: 600, height: 400, line: 84, reach: 70, hasPill: false)

    var path: CGPath {
        let path = CGMutablePath()
        for step in 0...240 {
            let t = Double(step) / 240
            let y = sin(t * 4.5 * .pi) * exp(-3.2 * t) * min(1, t * 9)
            let point = CGPoint(x: 512 - width / 2 + width * t, y: 512 + height * y)
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

func trace(_ g: CGContext, _ path: CGPath, width: Double) {
    g.addPath(path)
    g.setLineWidth(width)
    g.setLineCap(.round)
    g.setLineJoin(.round)
}

/// The light round the line: many strokes, each a little narrower, add up to a soft fading that
/// then lets the colours through, amber above the middle and blue below.
func light(_ g: CGContext, _ curve: Curve) {
    let steps = 48
    let mask = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 1024,
                         space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    for step in 0..<steps {
        let part = Double(step + 1) / Double(steps)
        trace(mask, curve.path, width: curve.line + curve.reach * 2 * (1 - part))
        mask.setStrokeColor(gray: 0.82 * pow(part, 2.2), alpha: 1)
        mask.strokePath()
    }
    g.saveGState()
    g.clip(to: CGRect(x: 0, y: 0, width: 1024, height: 1024), mask: mask.makeImage()!)
    let far = curve.height * 0.55 + curve.line / 2
    g.drawLinearGradient(gradient([(0, paint(1, 0.6, 0.18)), (0.5, paint(0.72, 0.85, 0.6)), (1, paint(0.14, 0.7, 1))]),
                         start: CGPoint(x: 512, y: 512 + far), end: CGPoint(x: 512, y: 512 - far),
                         options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    g.restoreGState()
}

/// A fine line just inside a rounded shape, lit from above.
func rim(_ g: CGContext, _ rect: CGRect, radius: CGFloat, width: CGFloat, _ alphas: [CGFloat]) {
    g.saveGState()
    g.addPath(CGPath(roundedRect: rect.insetBy(dx: width / 2, dy: width / 2), cornerWidth: radius - width / 2,
                     cornerHeight: radius - width / 2, transform: nil))
    g.setLineWidth(width)
    g.replacePathWithStrokedPath()
    g.clip()
    g.drawLinearGradient(gradient(zip([0, 0.5, 1], alphas).map { ($0, NSColor(white: 1, alpha: $1)) }),
                         start: CGPoint(x: 512, y: rect.maxY), end: CGPoint(x: 512, y: rect.minY), options: [])
    g.restoreGState()
}

/// The icon on a 1024 canvas, following the macOS grid: an 824-point body with room for its shadow.
func drawIcon(_ g: CGContext, _ curve: Curve) {
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)
    g.saveGState()
    g.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: NSColor(white: 0, alpha: 0.38).cgColor)
    g.addPath(shape)
    g.setFillColor(NSColor.black.cgColor)
    g.fillPath()
    g.restoreGState()

    g.saveGState()
    g.addPath(shape)
    g.clip()
    // Graphite, a little lighter at the top.
    g.drawLinearGradient(gradient([(0, paint(0.17, 0.173, 0.187)), (1, paint(0.05, 0.051, 0.055))]),
                         start: CGPoint(x: 512, y: body.maxY), end: CGPoint(x: 512, y: body.minY), options: [])
    // What the line throws on it, mostly where it swings.
    g.setBlendMode(.plusLighter)
    for (red, green, blue, y) in [(1.0, 0.6, 0.18, 610.0), (0.14, 0.7, 1.0, 414.0)] {
        g.saveGState()
        g.translateBy(x: 400, y: y)
        g.scaleBy(x: 1.35, y: 0.8)
        g.drawRadialGradient(gradient([(0, paint(red, green, blue, 0.12)), (0.5, paint(red, green, blue, 0.045)), (1, paint(red, green, blue, 0))]),
                             startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 330, options: [])
        g.restoreGState()
    }
    g.restoreGState()
    rim(g, body, radius: 186, width: 4, [0.30, 0.06, 0.04])

    if curve.hasPill {
        let pill = CGRect(x: 512 - 350, y: 512 - 160, width: 700, height: 320)
        g.saveGState()
        g.addPath(CGPath(roundedRect: pill, cornerWidth: 160, cornerHeight: 160, transform: nil))
        g.clip()
        g.drawLinearGradient(gradient([(0, NSColor(white: 1, alpha: 0.13)), (1, NSColor(white: 1, alpha: 0.07))]),
                             start: CGPoint(x: 512, y: pill.maxY), end: CGPoint(x: 512, y: pill.minY), options: [])
        g.restoreGState()
        rim(g, pill, radius: 160, width: 5, [0.60, 0.12, 0.42])
    }

    g.saveGState()
    g.addPath(shape)
    g.clip()
    g.setBlendMode(.plusLighter)
    light(g, curve)
    g.restoreGState()
    trace(g, curve.path, width: curve.line)
    g.setStrokeColor(NSColor.white.cgColor)
    g.strokePath()
}

func image(_ curve: Curve) -> NSImage {
    let image = NSImage(size: NSSize(width: 1024, height: 1024))
    image.addRepresentation(bitmap(1024, 1024) { drawIcon($0, curve) })
    return image
}
let whole = image(.whole), small = image(.small)
/// The drawing for a size in pixels.
func image(for pixels: Int) -> NSImage { pixels <= 32 ? small : whole }

let iconset = folder.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
func write(_ rep: NSBitmapImageRep, _ url: URL) throws { try rep.representation(using: .png, properties: [:])!.write(to: url) }
try write(whole.representations[0] as! NSBitmapImageRep, folder.appendingPathComponent("AppIcon-1024.png"))

// The sheet: big, then the Dock and list sizes, on light and on dark.
try write(bitmap(1400, 720) { g in
    g.interpolationQuality = .high
    for (index, ground) in [NSColor(white: 0.93, alpha: 1), NSColor(white: 0.13, alpha: 1)].enumerated() {
        let left = CGFloat(index) * 700
        g.setFillColor(ground.cgColor)
        g.fill(CGRect(x: left, y: 0, width: 700, height: 720))
        whole.draw(in: CGRect(x: left + 40, y: 150, width: 420, height: 420))
        var y: CGFloat = 520
        for size: CGFloat in [128, 64, 32, 16] {
            y -= size
            image(for: Int(size)).draw(in: CGRect(x: left + 500, y: y, width: size, height: size))
            y -= 36
        }
    }
}, folder.appendingPathComponent("icon-sheet.png"))

// Every size an .icns holds, each drawn down from a 1024 original.
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        try write(bitmap(pixels, pixels) { g in
            g.interpolationQuality = .high
            image(for: pixels).draw(in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        }, iconset.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}
print("wrote", folder.path)
