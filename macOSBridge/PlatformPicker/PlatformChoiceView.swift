//
//  PlatformChoiceView.swift
//  macOSBridge
//
//  A smart home platform to pick, as System Settings shows Appearance: a
//  picture, a ring around it once it's picked, and its name under it. Used in
//  Settings → General and in the first-launch picker
//

import AppKit

final class PlatformChoiceView: NSView {

    struct Style {
        let picture: NSSize
        let radius: CGFloat
        /// Bold once picked, as in System Settings. The first-launch picker
        /// has nothing picked, so its names are always bold.
        let boldWhenSelected: Bool
        let titleSize: CGFloat

        static let settings = Style(picture: NSSize(width: 88, height: 56), radius: 7, boldWhenSelected: true, titleSize: 12)
        static let onboarding = Style(picture: NSSize(width: 196, height: 124), radius: 12, boldWhenSelected: false, titleSize: 13)
    }

    let platform: SelectedPlatform
    var onSelect: (() -> Void)?
    var isSelected = false {
        didSet { updateLook() }
    }

    private let style: Style
    private let titleLabel: NSTextField
    private let pictureGuide = NSLayoutGuide()
    private var isHovered = false {
        didSet { needsDisplay = true }
    }
    private var isPressed = false {
        didSet { needsDisplay = true }
    }

    private static let ringWidth: CGFloat = 3
    private static let ringGap: CGFloat = 2
    private static var ringInset: CGFloat { ringWidth + ringGap }

    init(platform: SelectedPlatform, title: String, subtitle: String? = nil, style: Style) {
        self.platform = platform
        self.style = style
        titleLabel = NSTextField(labelWithString: title)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(title)

        addLayoutGuide(pictureGuide)
        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.setAccessibilityElement(false)
        addSubview(titleLabel)

        let inset = Self.ringInset
        NSLayoutConstraint.activate([
            pictureGuide.topAnchor.constraint(equalTo: topAnchor, constant: inset),
            pictureGuide.centerXAnchor.constraint(equalTo: centerXAnchor),
            pictureGuide.widthAnchor.constraint(equalToConstant: style.picture.width),
            pictureGuide.heightAnchor.constraint(equalToConstant: style.picture.height),
            widthAnchor.constraint(greaterThanOrEqualToConstant: style.picture.width + 2 * inset),
            widthAnchor.constraint(greaterThanOrEqualTo: titleLabel.widthAnchor),
            titleLabel.topAnchor.constraint(equalTo: pictureGuide.bottomAnchor, constant: inset + 4),
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor)
        ])
        // As narrow as the picture and the name allow
        let narrow = widthAnchor.constraint(equalToConstant: 0)
        narrow.priority = .init(1)
        narrow.isActive = true

        var last: NSView = titleLabel
        if let subtitle {
            let label = NSTextField(wrappingLabelWithString: subtitle)
            label.isSelectable = false
            label.font = .systemFont(ofSize: 11)
            label.textColor = .secondaryLabelColor
            label.alignment = .center
            label.maximumNumberOfLines = 2
            label.preferredMaxLayoutWidth = style.picture.width
            label.translatesAutoresizingMaskIntoConstraints = false
            label.setAccessibilityElement(false)
            addSubview(label)
            NSLayoutConstraint.activate([
                label.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
                label.centerXAnchor.constraint(equalTo: centerXAnchor),
                label.widthAnchor.constraint(lessThanOrEqualToConstant: style.picture.width)
            ])
            setAccessibilityHelp(subtitle)
            last = label
        }
        last.bottomAnchor.constraint(equalTo: bottomAnchor).isActive = true
        updateLook()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func updateLook() {
        let bold = isSelected || !style.boldWhenSelected
        titleLabel.font = .systemFont(ofSize: style.titleSize, weight: bold ? .semibold : .regular)
        titleLabel.textColor = bold ? .labelColor : .secondaryLabelColor
        setAccessibilityValue(isSelected)
        needsDisplay = true
    }

    // MARK: - Drawing

    private var pictureRect: NSRect { pictureGuide.frame }

    private var ring: NSBezierPath {
        let offset = Self.ringGap + Self.ringWidth / 2
        let radius = style.radius + offset
        let path = NSBezierPath(roundedRect: pictureRect.insetBy(dx: -offset, dy: -offset), xRadius: radius, yRadius: radius)
        path.lineWidth = Self.ringWidth
        return path
    }

    override func draw(_ dirtyRect: NSRect) {
        PlatformArtwork.draw(platform, in: pictureRect, radius: style.radius, isPressed: isPressed)
        if isSelected {
            NSColor.controlAccentColor.setStroke()
            ring.stroke()
        } else if isHovered {
            NSColor.controlAccentColor.withAlphaComponent(0.4).setStroke()
            ring.stroke()
        }
    }

    // MARK: - Clicking

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
    }

    override func mouseDragged(with event: NSEvent) {
        isPressed = bounds.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        guard isPressed else { return }
        isPressed = false
        onSelect?()
    }

    // As with buttons, only while keyboard navigation is on
    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var canBecomeKeyView: Bool { acceptsFirstResponder && super.canBecomeKeyView }
    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: pictureRect, xRadius: style.radius, yRadius: style.radius).fill()
    }

    override func keyDown(with event: NSEvent) {
        guard event.charactersIgnoringModifiers == " " else { return super.keyDown(with: event) }
        onSelect?()
    }

    override func accessibilityPerformPress() -> Bool {
        onSelect?()
        return true
    }
}

// MARK: - Pictures

/// A platform's colours with its logo in white.
enum PlatformArtwork {

    static func draw(_ platform: SelectedPlatform, in rect: NSRect, radius: CGFloat, isPressed: Bool = false) {
        guard rect.width > 0, let colors = colors(platform) else { return }
        let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        NSGradient(starting: colors.top, ending: colors.bottom)?.draw(in: rect, angle: -90)

        // A large faint logo running off the corner, as wallpapers have
        drawLogo(platform, centre: NSPoint(x: rect.maxX - rect.height * 0.13, y: rect.minY + rect.height * 0.26), height: rect.height * 1.15, alpha: 0.13, isPlain: true)
        drawLogo(platform, centre: NSPoint(x: rect.midX, y: rect.midY), height: rect.height * 0.42, alpha: 0.95, isPlain: false)

        // Light from above
        NSGradient(starting: NSColor.white.withAlphaComponent(0.18), ending: NSColor.white.withAlphaComponent(0))?
            .draw(in: NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2), angle: -90)
        if isPressed {
            NSColor.black.withAlphaComponent(0.15).setFill()
            rect.fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        // A hairline edge, as on System Settings' pictures
        let edge = NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), xRadius: radius - 0.25, yRadius: radius - 0.25)
        edge.lineWidth = 0.5
        NSColor.black.withAlphaComponent(0.12).setStroke()
        edge.stroke()
    }

    private static func colors(_ platform: SelectedPlatform) -> (top: NSColor, bottom: NSColor)? {
        switch platform {
        case .homeKit:
            return (NSColor(srgbRed: 1.0, green: 0.77, blue: 0.26, alpha: 1), NSColor(srgbRed: 0.98, green: 0.52, blue: 0.11, alpha: 1))
        case .homeAssistant:
            return (NSColor(srgbRed: 0.13, green: 0.77, blue: 0.97, alpha: 1), NSColor(srgbRed: 0.03, green: 0.52, blue: 0.85, alpha: 1))
        case .none:
            return nil
        }
    }

    /// - Parameters:
    ///   - height: of Home Assistant's house, roof to floor. HomeKit's house
    ///     is lines only, and at the same height it looks smaller.
    ///   - isPlain: Home Assistant's house without its tree, which cropped
    ///     in a corner reads as something else.
    private static func drawLogo(_ platform: SelectedPlatform, centre: NSPoint, height: CGFloat, alpha: CGFloat, isPlain: Bool) {
        switch platform {
        case .homeKit: drawHomeKit(centre: centre, height: height * 1.12, alpha: alpha)
        case .homeAssistant: drawHomeAssistant(centre: centre, height: height, alpha: alpha, withTree: !isPlain)
        case .none: break
        }
    }

    /// Apple's own HomeKit glyph.
    private static func drawHomeKit(centre: NSPoint, height: CGFloat, alpha: CGFloat) {
        // Measured: the house fills 85% of the symbol's height, and the
        // symbol is 1.22 times as high as its point size
        let imageHeight = height / 0.85
        let configuration = NSImage.SymbolConfiguration(pointSize: imageHeight / 1.22, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        guard let image = NSImage(systemSymbolName: "homekit", accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
        let imageWidth = imageHeight * image.size.width / image.size.height
        image.draw(in: NSRect(x: centre.x - imageWidth / 2, y: centre.y - imageHeight / 2, width: imageWidth, height: imageHeight), from: .zero, operation: .sourceOver, fraction: alpha)
    }

    /// Home Assistant's house, with its tree cut out.
    private static func drawHomeAssistant(centre: NSPoint, height: CGFloat, alpha: CGFloat, withTree: Bool) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        // Drawn on a 100 by 100 grid, top down, where the house is 95 high
        let scale = height / 95
        let origin = NSPoint(x: centre.x - 50 * scale, y: centre.y - 47.5 * scale)
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            NSPoint(x: origin.x + x * scale, y: origin.y + (100 - y) * scale)
        }

        let house = NSBezierPath()
        house.move(to: point(0, 100))
        house.line(to: point(0, 56))
        house.curve(to: point(5.5, 44.5), controlPoint1: point(0, 51), controlPoint2: point(2, 48))
        house.line(to: point(45, 5))
        house.curve(to: point(55, 5), controlPoint1: point(48, 2), controlPoint2: point(52, 2))
        house.line(to: point(94.5, 44.5))
        house.curve(to: point(100, 56), controlPoint1: point(98, 48), controlPoint2: point(100, 51))
        house.line(to: point(100, 100))
        house.close()

        let tree = NSBezierPath()
        tree.lineWidth = 7.2 * scale
        tree.move(to: point(50, 34.6))
        tree.line(to: point(50, 100))
        tree.move(to: point(74.6, 60))
        tree.line(to: point(50, 84.6))
        tree.move(to: point(25.2, 74.6))
        tree.line(to: point(50, 99.4))
        let nodes = NSBezierPath()
        for (x, y) in [(50, 34.6), (74.6, 60), (25.2, 74.6)] as [(CGFloat, CGFloat)] {
            let centre = point(x, y), r = 8.4 * scale
            nodes.appendOval(in: NSRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r))
        }

        context.saveGState()
        context.setAlpha(alpha)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        NSColor.white.setFill()
        house.fill()
        if withTree {
            context.setBlendMode(.destinationOut)
            NSColor.white.set()
            tree.stroke()
            nodes.fill()
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }
}
