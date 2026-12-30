import AppKit

/// The theme switch in the toolbar: a clear glass lens that slides from sun to dusk to moon,
/// passing through an eclipse on the way. The eclipse is gold only for the sun; dusk is lavender, midnight mint.
@MainActor
final class LookSwitch: NSView {
    var onPick: ((Int) -> Void)?

    private static let cell = NSSize(width: 38, height: 30)
    private let buttons: [NSButton]
    private let track = Glass(), lens = Glass()
    private let eclipse = CAShapeLayer()
    private var selected: Int?

    init(_ choices: [(symbol: String, title: String)]) {
        buttons = choices.map { choice in
            let image = NSImage(systemSymbolName: choice.symbol, accessibilityDescription: choice.title) ?? NSImage()
            let button = NSButton(image: image, target: nil, action: nil)
            button.isBordered = false
            button.symbolConfiguration = .init(pointSize: 14, weight: .regular)
            button.toolTip = choice.title
            button.setAccessibilityLabel(choice.title)
            return button
        }
        let size = NSSize(width: Self.cell.width * CGFloat(choices.count), height: Self.cell.height)
        super.init(frame: NSRect(origin: .zero, size: size))
        wantsLayer = true
        layer?.masksToBounds = false
        widthAnchor.constraint(equalToConstant: size.width).isActive = true
        heightAnchor.constraint(equalToConstant: size.height).isActive = true
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel("Theme")

        track.shape(NSRect(origin: .zero, size: size))
        lens.shape(NSRect(origin: .zero, size: Self.cell).insetBy(dx: 1, dy: 2))
        lens.opacity = 0
        eclipse.path = CGPath(ellipseIn: CGRect(x: -7, y: -7, width: 14, height: 14), transform: nil)
        eclipse.position = CGPoint(x: lens.bounds.midX, y: lens.bounds.midY)
        eclipse.fillColor = nil
        eclipse.lineWidth = 1.5
        eclipse.shadowOffset = .zero
        eclipse.shadowRadius = 5
        eclipse.shadowOpacity = 1
        eclipse.opacity = 0
        lens.addSublayer(eclipse)
        layer?.addSublayer(track)
        layer?.addSublayer(lens)

        for (index, button) in buttons.enumerated() {
            button.frame = NSRect(x: CGFloat(index) * Self.cell.width, y: 0, width: Self.cell.width, height: Self.cell.height)
            button.tag = index
            button.target = self
            button.action = #selector(pick)
            addSubview(button)
        }
        color()
    }

    required init?(coder: NSCoder) { nil }

    @objc private func pick(_ sender: NSButton) {
        select(sender.tag)
        onPick?(sender.tag)
    }

    /// Moves the lens. `nil` is a theme that isn't one of the choices, and hides it.
    func select(_ index: Int?) {
        guard index != selected else { return }
        let from = selected
        selected = index
        color()
        if let index { ring(for: index) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        lens.opacity = index == nil ? 0 : 1
        guard let index else { return }
        let end = (CGFloat(index) + 0.5) * Self.cell.width
        let start = lens.presentation()?.position.x ?? lens.position.x
        lens.position = CGPoint(x: end, y: Self.cell.height / 2)
        guard from != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }

        let slide = CASpringAnimation(keyPath: "position.x")
        slide.fromValue = start
        slide.toValue = end
        slide.stiffness = 210
        slide.damping = 21
        slide.duration = slide.settlingDuration
        lens.add(slide, forKey: "slide")

        let glow = CAKeyframeAnimation(keyPath: "opacity")
        glow.values = [0, 1, 1, 0]
        glow.keyTimes = [0, 0.3, 0.6, 1]
        glow.duration = 0.5
        eclipse.add(glow, forKey: "glow")

        // The new symbol waits under the eclipse, then comes up.
        let rise = CAKeyframeAnimation(keyPath: "opacity")
        rise.values = [0, 0, 1]
        rise.keyTimes = [0, 0.6, 1]
        rise.duration = 0.55
        buttons[index].wantsLayer = true
        buttons[index].layer?.add(rise, forKey: "rise")
    }

    private static let rings = ["#c98a3c", "#bda6f7", "#bee9e9"]
    /// The rims take the same colors as in the window. Midnight keeps the clear one.
    private static let rims: [Int: String] = [0: rings[0], 1: rings[1]]

    private func ring(for index: Int) {
        guard Self.rings.indices.contains(index), let color = NSColor(hex: Self.rings[index])?.cgColor else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        eclipse.strokeColor = color
        eclipse.shadowColor = color
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        color()
    }

    private func color() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let tint = selected.flatMap { Self.rims[$0] }.flatMap { NSColor(hex: $0) }
        track.color(dark: dark, strength: 0.5, tint: tint)
        lens.color(dark: dark, strength: 1, tint: tint)
        CATransaction.commit()
        for (index, button) in buttons.enumerated() {
            button.contentTintColor = index == selected ? .labelColor : .secondaryLabelColor
        }
    }
}

/// A clear pill whose edge catches the light at the top left and bottom right.
@MainActor
private final class Glass: CALayer {
    private let rim = CAGradientLayer()
    private let line = CAShapeLayer()

    func shape(_ frame: CGRect) {
        self.frame = frame
        cornerRadius = frame.height / 2
        rim.frame = bounds
        rim.startPoint = CGPoint(x: 0.1, y: 1)
        rim.endPoint = CGPoint(x: 0.9, y: 0)
        rim.locations = [0, 0.35, 0.65, 1]
        line.path = CGPath(roundedRect: bounds.insetBy(dx: 0.6, dy: 0.6), cornerWidth: bounds.height / 2 - 0.6,
                           cornerHeight: bounds.height / 2 - 0.6, transform: nil)
        line.fillColor = nil
        line.strokeColor = .black
        line.lineWidth = 1.2
        rim.mask = line
        addSublayer(rim)
    }

    func color(dark: Bool, strength: CGFloat, tint: NSColor?) {
        let light: (CGFloat) -> CGColor = { (tint ?? NSColor(white: dark ? 1 : 0.25, alpha: 1)).withAlphaComponent($0 * strength).cgColor }
        rim.colors = dark || tint != nil ? [light(0.95), light(0.25), light(0.2), light(0.8)] : [light(0.3), light(0.14), light(0.14), light(0.4)]
        backgroundColor = NSColor(white: 1, alpha: (dark ? 0.1 : 0.5) * strength * strength).cgColor
        shadowColor = .black
        shadowOpacity = strength == 1 ? (dark ? 0.35 : 0.14) : 0
        shadowRadius = 4
        shadowOffset = CGSize(width: 0, height: -2)
    }
}
