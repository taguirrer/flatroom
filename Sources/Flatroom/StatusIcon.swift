import AppKit

/// The menu bar icon: a pill the size of the battery holding a response that swings and then
/// settles flat, which is what the app does to a room. Template images, so the menu bar colours
/// them. All are as wide as each other, so nothing in the menu bar moves when the state changes.
enum StatusIcon {
    enum State: CaseIterable {
        case correcting
        /// Filled in: the user is comparing, and should go back.
        case bypass
        /// On, with no output to correct.
        case waiting
        case starting, failed, off
    }

    private static let size = NSSize(width: 25, height: 13)

    static func image(_ state: State) -> NSImage {
        let image = NSImage(size: size, flipped: false) { bounds in
            let capsule = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.625, dy: 0.625),
                                       xRadius: bounds.height / 2, yRadius: bounds.height / 2)
            capsule.lineWidth = 1.25
            NSColor.black.set()
            switch state {
            case .correcting:
                capsule.stroke()
                response(in: bounds).stroke()
            case .bypass:
                capsule.fill()
                capsule.stroke()
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                response(in: bounds).stroke()
            case .waiting:
                NSColor.black.withAlphaComponent(0.45).set()
                capsule.stroke()
                response(in: bounds).stroke()
            case .starting:
                capsule.stroke()
                for offset in [-4.0, 0, 4] { dot(NSPoint(x: bounds.midX + offset, y: bounds.midY)) }
            case .failed:
                capsule.stroke()
                NSBezierPath(roundedRect: NSRect(x: bounds.midX - 0.75, y: bounds.midY - 1.25, width: 1.5, height: 5),
                             xRadius: 0.75, yRadius: 0.75).fill()
                dot(NSPoint(x: bounds.midX, y: bounds.midY - 3))
            case .off:
                NSColor.black.withAlphaComponent(0.45).set()
                capsule.stroke()
                let slash = NSBezierPath()
                slash.move(to: NSPoint(x: bounds.minX + 6, y: bounds.minY + 1))
                slash.line(to: NSPoint(x: bounds.maxX - 6, y: bounds.maxY - 1))
                slash.lineWidth = 1.5
                slash.lineCapStyle = .round
                NSColor.black.set()
                slash.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Flatroom"
        return image
    }

    /// The same curve as `scripts/make-icon.swift` draws on the app icon.
    private static func response(in bounds: NSRect) -> NSBezierPath {
        let path = NSBezierPath(), left = bounds.minX + 4.5, width = bounds.width - 9
        for step in 0...40 {
            let t = Double(step) / 40
            let height = 4.6 * sin(t * 4.5 * .pi) * exp(-3.2 * t) * min(1, t * 9)
            let point = NSPoint(x: left + width * t, y: bounds.midY + height)
            if step == 0 { path.move(to: point) } else { path.line(to: point) }
        }
        path.lineWidth = 1.4
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        return path
    }

    private static func dot(_ centre: NSPoint) {
        NSBezierPath(ovalIn: NSRect(x: centre.x - 0.85, y: centre.y - 0.85, width: 1.7, height: 1.7)).fill()
    }
}
