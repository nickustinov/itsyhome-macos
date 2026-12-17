//
//  SettingsCardView.swift
//  macOSBridge
//
//  Rounded cards that settings rows sit in, as in System Settings
//

import AppKit

/// Sizes and colours measured in System Settings on macOS 27.
enum SettingsStyle {
    static let sidebarWidth: CGFloat = 232
    static let contentWidth: CGFloat = 548

    /// Space around a pane's cards.
    static let paneInset: CGFloat = 20
    static let paneTopInset: CGFloat = 12

    static let cardRadius: CGFloat = 12
    /// Space above and under a row's content.
    static let cardPadding: CGFloat = 10
    /// Space at a row's sides. Wider than in System Settings, for the drag
    /// handles in it.
    static let cardInset: CGFloat = 16
    static let dragHandleInset: CGFloat = 6
    static let cardSpacing: CGFloat = 10
    /// Extra space above a section's header, on top of cardSpacing.
    static let headerTopInset: CGFloat = 20

    static let cardColor = NSColor.quaternarySystemFill
    static let separatorColor = NSColor.tertiarySystemFill
    /// Fill of the round chevron in a pop-up button.
    static let controlColor = NSColor.secondarySystemFill
    /// Behind a row that can be clicked, under the pointer and while clicked.
    static let hoverColor = NSColor.quaternarySystemFill
    static let pressedColor = NSColor.tertiarySystemFill
    static let highlightInset: CGFloat = 4
}

/// An empty card, for content that isn't made of rows.
class CardBoxView: NSView {

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        SettingsStyle.cardColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: SettingsStyle.cardRadius, yRadius: SettingsStyle.cardRadius).fill()
    }
}

/// A card with a hairline between its rows. Hidden rows take no space.
final class SettingsCardView: CardBoxView {

    private let stackView = NSStackView()

    var rows: [NSView] { stackView.arrangedSubviews }

    /// Greys out the rows, the ones set later too.
    var isDimmed = false {
        didSet { dimRows() }
    }

    private func dimRows() {
        rows.forEach { ($0 as? SettingsRow)?.isDimmed = isDimmed }
    }

    init(rows: [NSView]) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 1 // the hairline
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        setRows(rows)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setRows(_ rows: [NSView]) {
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for row in rows {
            row.translatesAutoresizingMaskIntoConstraints = false
            stackView.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        }
        dimRows()
    }

    override func layout() {
        super.layout()
        needsDisplay = true // the hairlines follow the rows
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        SettingsStyle.separatorColor.setFill()
        for row in rows.filter({ !$0.isHidden }).dropFirst() {
            let frame = convert(row.bounds, from: row)
            NSRect(
                x: SettingsStyle.cardInset,
                y: frame.minY - 1,
                width: bounds.width - 2 * SettingsStyle.cardInset,
                height: 1
            ).fill(using: .sourceOver)
        }
    }
}

/// Rounded background with a blue tint for Pro-related sections
class ProTintBoxView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let color = isDark
            ? NSColor(red: 0.12, green: 0.16, blue: 0.25, alpha: 1.0)
            : NSColor(red: 0.92, green: 0.95, blue: 1.0, alpha: 1.0)
        color.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: SettingsStyle.cardRadius, yRadius: SettingsStyle.cardRadius).fill()
    }
}
