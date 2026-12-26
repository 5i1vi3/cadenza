// Draws the app icon: a rising line with a pause in it. Usage: icon.swift <out.iconset>
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let side = points * scale, s = CGFloat(side) / 1024
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor(srgbRed: 7 / 255, green: 7 / 255, blue: 37 / 255, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s),
                     xRadius: 185 * s, yRadius: 185 * s).fill()
        NSColor(srgbRed: 250 / 255, green: 210 / 255, blue: 165 / 255, alpha: 1).setStroke()
        let line = NSBezierPath()
        line.move(to: NSPoint(x: 270 * s, y: 370 * s)); line.line(to: NSPoint(x: 455 * s, y: 455 * s))
        line.move(to: NSPoint(x: 590 * s, y: 525 * s)); line.line(to: NSPoint(x: 754 * s, y: 654 * s))
        line.lineWidth = 44 * s
        line.lineCapStyle = .round
        line.stroke()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
