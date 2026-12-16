//
//  SettingsPopUpButton.swift
//  macOSBridge
//
//  Pop-up button that looks like the ones in System Settings
//

import AppKit

/// Plain text followed by a round chevron; under the pointer the circle grows
/// into a button around both. SwiftUI's grouped forms draw their pickers this
/// way; AppKit has no bezel style for it.
final class SettingsPopUpButton: NSPopUpButton {

    static let height: CGFloat = 24

    private static let circleSize: CGFloat = 20
    private static let circleInset: CGFloat = 3
    private static let gap: CGFloat = 12
    private static let titleInset: CGFloat = 12

    private var isHovered = false {
        didSet { needsDisplay = true }
    }

    init() {
        super.init(frame: .zero, pullsDown: false)
        isBordered = false
        setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func attributes(color: NSColor) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        style.lineBreakMode = .byTruncatingTail
        return [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: color, .paragraphStyle: style]
    }

    override var intrinsicContentSize: NSSize {
        let widest = itemTitles.map { ($0 as NSString).size(withAttributes: attributes(color: .labelColor)).width }.max() ?? 0
        return NSSize(
            width: Self.titleInset + ceil(widest) + Self.gap + Self.circleSize + Self.circleInset,
            height: Self.height
        )
    }

    override var isEnabled: Bool {
        didSet { needsDisplay = true }
    }

    // MARK: - Hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        let color: NSColor = isEnabled ? .labelColor : .tertiaryLabelColor
        let title = (titleOfSelectedItem ?? "") as NSString
        let titleSize = title.size(withAttributes: attributes(color: color))

        let circle = NSRect(
            x: bounds.maxX - Self.circleInset - Self.circleSize,
            y: bounds.midY - Self.circleSize / 2,
            width: Self.circleSize,
            height: Self.circleSize
        )
        let titleRight = circle.minX - Self.gap
        let titleLeft = max(Self.titleInset, titleRight - ceil(titleSize.width))

        SettingsStyle.controlColor.setFill()
        if isHovered && isEnabled {
            // The button is as wide as the title shown, not the widest one
            let button = NSRect(x: titleLeft - Self.titleInset, y: 0, width: bounds.maxX - titleLeft + Self.titleInset, height: bounds.height)
            NSBezierPath(roundedRect: button, xRadius: 6, yRadius: 6).fill()
        } else {
            NSBezierPath(ovalIn: circle).fill()
        }

        let symbol = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        if let chevron = NSImage(systemSymbolName: "chevron.up.chevron.down", accessibilityDescription: nil)?.withSymbolConfiguration(symbol) {
            chevron.draw(in: NSRect(
                x: circle.midX - chevron.size.width / 2,
                y: circle.midY - chevron.size.height / 2,
                width: chevron.size.width,
                height: chevron.size.height
            ))
        }

        title.draw(
            in: NSRect(x: titleLeft, y: bounds.midY - titleSize.height / 2, width: titleRight - titleLeft, height: titleSize.height),
            withAttributes: attributes(color: color)
        )
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }
}
