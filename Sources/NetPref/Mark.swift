import AppKit

enum NetPrefMark {
    // Draw in a 20-point square so the same paths stay legible in the menu bar.
    static func draw(in rect: NSRect, radio: NSColor, cable: NSColor) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let transform = NSAffineTransform()
        transform.translateX(by: rect.minX, yBy: rect.minY)
        transform.scaleX(by: rect.width / 20, yBy: rect.height / 20)
        transform.concat()

        radio.setStroke()
        for (halfWidth, y, rise) in [(8.0, 14.0, 5.3), (4.9, 11.7, 3.3)] {
            let arc = NSBezierPath()
            arc.move(to: NSPoint(x: 10 - halfWidth, y: y))
            arc.curve(to: NSPoint(x: 10 + halfWidth, y: y),
                      controlPoint1: NSPoint(x: 10 - halfWidth * 0.44, y: y + rise),
                      controlPoint2: NSPoint(x: 10 + halfWidth * 0.44, y: y + rise))
            arc.lineWidth = 1.8
            arc.lineCapStyle = .round
            arc.stroke()
        }

        cable.setFill()
        for x in [7.7, 10.8] {
            NSBezierPath(roundedRect: NSRect(x: x, y: 7.1, width: 1.5, height: 2.9),
                         xRadius: 0.7, yRadius: 0.7).fill()
        }
        NSBezierPath(roundedRect: NSRect(x: 6.2, y: 3.6, width: 7.6, height: 4.5),
                     xRadius: 1.9, yRadius: 1.9).fill()
        NSBezierPath(roundedRect: NSRect(x: 9.1, y: 0.8, width: 1.8, height: 4),
                     xRadius: 0.8, yRadius: 0.8).fill()
    }

    static let menuImage: NSImage = {
        let image = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { rect in
            draw(in: rect.insetBy(dx: 0.5, dy: 0.5), radio: .black, cable: .black)
            return true
        }
        image.isTemplate = true
        return image
    }()
}
