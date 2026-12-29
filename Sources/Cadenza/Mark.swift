import AppKit

/// Cadenza's marks, each a few leaning bars. The app is a rest; the other three say what it is doing.
/// The page has the same table.
enum Mark: String {
    case rest, downbeat, caesura, swing

    private struct Bar {
        var width, height, x, y, lean: CGFloat
        /// Leans from its foot, not from its middle.
        var foot = false
        var strength: CGFloat = 1
        /// Takes the leading color.
        var leads = false
    }

    private var bars: [Bar] {
        switch self {
        case .rest:
            return [Bar(width: 0.46, height: 0.2, x: -0.47, y: -0.33, lean: 32), Bar(width: 0.46, height: 0.2, x: 0.47, y: 0.33, lean: 32),
                    Bar(width: 0.27, height: 0.82, x: 0, y: 0, lean: -14, leads: true)]
        case .downbeat:
            return [Bar(width: 0.45, height: 0.2, x: -0.46, y: -0.45, lean: 0), Bar(width: 0.37, height: 0.2, x: 0.5, y: -0.45, lean: 0),
                    Bar(width: 0.29, height: 1.12, x: -0.03, y: -0.54, lean: -17, foot: true, leads: true)]
        case .caesura:
            return [Bar(width: 0.31, height: 1.12, x: -0.29, y: 0, lean: 0),
                    Bar(width: 0.31, height: 1.12, x: 0.15, y: -0.56, lean: -19, foot: true, leads: true)]
        case .swing:
            return [Bar(width: 0.3, height: 1.2, x: 0, y: -0.6, lean: 25, foot: true, strength: 0.3, leads: true),
                    Bar(width: 0.3, height: 1.2, x: 0, y: -0.6, lean: 3, foot: true, strength: 0.55, leads: true),
                    Bar(width: 0.3, height: 1.2, x: 0, y: -0.6, lean: -19, foot: true, leads: true)]
        }
    }

    /// Without colors this is a template image, which the menu bar tints itself.
    func image(size: CGFloat, lead: NSColor? = nil, rest: NSColor? = nil) -> NSImage {
        let bars = self.bars
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
            let unit = size / 1.5
            for bar in bars {
                let shape = NSBezierPath(roundedRect: NSRect(x: -bar.width / 2, y: bar.foot ? 0 : -bar.height / 2,
                                                             width: bar.width, height: bar.height), xRadius: 0.05, yRadius: 0.05)
                let place = NSAffineTransform()
                place.translateX(by: size / 2, yBy: size / 2)
                place.scale(by: unit)
                place.translateX(by: bar.x, yBy: bar.y)
                place.rotate(byDegrees: bar.lean)
                shape.transform(using: place as AffineTransform)
                ((bar.leads ? lead : rest) ?? .black).withAlphaComponent(bar.strength).setFill()
                shape.fill()
            }
            return true
        }
        image.isTemplate = lead == nil
        return image
    }
}

extension NSColor {
    /// "#rrggbb"
    convenience init?(hex: String) {
        guard hex.count == 7, let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255,
                  blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}
