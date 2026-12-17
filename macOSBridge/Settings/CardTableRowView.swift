//
//  CardTableRowView.swift
//  macOSBridge
//
//  Table rows that together look like settings cards
//

import AppKit

/// Which part of its card a table row draws.
struct CardSegment: Equatable {
    let isFirst: Bool
    let isLast: Bool

    /// Each section of the Home list is a card: its header, then its rows. A
    /// divider between sections sits outside the cards (nil).
    static func segments(for items: [RoomTableItem]) -> [CardSegment?] {
        items.indices.map { index in
            if case .sectionDivider = items[index] { return nil }
            let isLast = index == items.count - 1 || items[index + 1].sectionToken != nil
            return CardSegment(isFirst: items[index].sectionToken != nil, isLast: isLast)
        }
    }
}

final class CardTableRowView: NSTableRowView {

    private let segment: CardSegment?
    private let topGap: CGFloat
    private let hasHairline: Bool

    /// - Parameters:
    ///   - topGap: empty space above the card, part of the row's height.
    ///   - hasHairline: whether a line separates this row from the one above.
    init(segment: CardSegment?, topGap: CGFloat = 0, hasHairline: Bool = true) {
        self.segment = segment
        self.topGap = topGap
        self.hasHairline = hasHairline && segment?.isFirst == false
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func drawBackground(in dirtyRect: NSRect) {
        guard let segment else { return }
        let card = NSRect(x: 0, y: topGap, width: bounds.width, height: bounds.height - topGap)

        // Round only the card's own corners: the others are outside the row
        let radius = SettingsStyle.cardRadius
        var shape = card
        if !segment.isFirst {
            shape.origin.y -= radius
            shape.size.height += radius
        }
        if !segment.isLast {
            shape.size.height += radius
        }
        NSGraphicsContext.saveGraphicsState()
        card.clip()
        SettingsStyle.cardColor.setFill()
        NSBezierPath(roundedRect: shape, xRadius: radius, yRadius: radius).fill()
        NSGraphicsContext.restoreGraphicsState()

        if hasHairline {
            SettingsStyle.separatorColor.setFill()
            NSRect(
                x: SettingsStyle.cardInset,
                y: card.minY,
                width: card.width - 2 * SettingsStyle.cardInset,
                height: 1
            ).fill(using: .sourceOver)
        }
    }
}

/// Row content that looks different under the pointer.
class HoverRowView: NSView {

    var isHovered = false {
        didSet { hoverChanged() }
    }

    func hoverChanged() {}

    /// The part of the row that the pointer has to be over.
    var hoverArea: NSRect { bounds }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))

        // After scrolling or a reload the row can already be under the pointer
        guard let window, window.isKeyWindow else { return }
        follow(window.mouseLocationOutsideOfEventStream)
    }

    private func follow(_ pointer: NSPoint) {
        let isInside = hoverArea.intersection(visibleRect).contains(convert(pointer, from: nil))
        if isInside != isHovered { isHovered = isInside }
    }

    override func mouseEntered(with event: NSEvent) {
        follow(event.locationInWindow)
    }

    override func mouseMoved(with event: NSEvent) {
        follow(event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }
}

/// A divider the menu shows, drawn stronger than the hairline between rows.
final class MenuDividerView: NSView {

    private let isBetweenCards: Bool

    init(isBetweenCards: Bool) {
        self.isBetweenCards = isBetweenCards
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(
            x: SettingsStyle.cardInset,
            y: isBetweenCards ? bounds.maxY - 1 : bounds.midY,
            width: bounds.width - 2 * SettingsStyle.cardInset,
            height: 1
        ).fill(using: .sourceOver)
    }
}
