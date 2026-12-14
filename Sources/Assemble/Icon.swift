// MIT License - Copyright (c) fintonlabs.com
import AppKit

/// The menu bar glyph: a heavy "A" inside a ring, clear of the ring on all
/// sides. Drawn in code as a template image so macOS tints it for light/dark
/// menu bars. Geometry is on an 18 × 18 pt canvas, origin bottom-left.
enum Icon {
    static func assemble() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()

            let ring = NSBezierPath(ovalIn: NSRect(x: 1, y: 1, width: 16, height: 16))
            ring.lineWidth = 1.4
            ring.stroke()

            let legs = NSBezierPath()
            legs.move(to: NSPoint(x: 5.2, y: 4.0))
            legs.line(to: NSPoint(x: 9.0, y: 12.9))
            legs.line(to: NSPoint(x: 12.8, y: 4.0))
            legs.lineWidth = 2.2
            legs.lineJoinStyle = .miter
            legs.lineCapStyle = .butt
            legs.stroke()

            NSBezierPath(rect: NSRect(x: 6.4, y: 6.5, width: 5.2, height: 1.7)).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Assemble"
        return image
    }
}
