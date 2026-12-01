import AppKit

@main
struct Icon {
    static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let pixels = points * scale
                let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                let transform = NSAffineTransform()
                transform.scale(by: CGFloat(pixels) / 100)
                transform.concat()
                let tile = NSBezierPath(roundedRect: NSRect(x: 6, y: 6, width: 88, height: 88),
                                        xRadius: 21, yRadius: 21)
                NSGradient(colors: [NSColor(srgbRed: 0.03, green: 0.16, blue: 0.25, alpha: 1),
                                    NSColor(srgbRed: 0.04, green: 0.40, blue: 0.43, alpha: 1)])!
                    .draw(in: tile, angle: 60)
                NSColor.white.withAlphaComponent(0.22).setStroke()
                tile.lineWidth = 0.65
                tile.stroke()
                NetPrefMark.draw(in: NSRect(x: 20, y: 19, width: 60, height: 60), radio: .white,
                                 cable: NSColor(srgbRed: 0.45, green: 0.97, blue: 0.80, alpha: 1))
                NSGraphicsContext.restoreGraphicsState()
                let suffix = scale == 2 ? "@2x" : ""
                let name = "icon_\(points)x\(points)\(suffix).png"
                try rep.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
            }
        }
    }
}
