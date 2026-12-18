//
//  SettingsRow.swift
//  macOSBridge
//
//  One row of a settings card: text on the left, a control on the right
//

import AppKit

/// Grows with its text, so a long translation wraps instead of being cut. The
/// control sits level with the title, as in System Settings.
final class SettingsRow: HoverRowView {

    let titleLabel: NSTextField
    private(set) var subtitleLabel: NSTextField?
    private let control: NSView?

    /// Makes everything left of the control clickable, and the row a button
    /// for the keyboard and VoiceOver.
    var onClick: (() -> Void)?
    private var isPressed = false {
        didSet { needsDisplay = true }
    }

    /// Greys out the text, for a row that can't be used while its pane's main
    /// switch is off. The pane disables the controls, which greys them out.
    var isDimmed = false {
        didSet {
            Self.labels(in: self).forEach { $0.alphaValue = isDimmed ? 0.5 : 1 }
        }
    }

    private static func labels(in view: NSView) -> [NSTextField] {
        if let field = view as? NSTextField { return field.isBezeled ? [] : [field] }
        return view is NSControl ? [] : view.subviews.flatMap(labels)
    }

    /// - Parameters:
    ///   - icon: shown before the text.
    ///   - badge: shown after the title ("PRO").
    ///   - footer: shown under the text, such as a link.
    ///   - control: a value, a control, or a stack of them.
    ///   - controlOnTop: a tall control, such as pictures to pick from, starts
    ///     level with the title instead of centring on it, as Appearance does
    ///     in System Settings.
    init(icon: NSView? = nil, title: String, badge: NSView? = nil, subtitle: String? = nil, footer: NSView? = nil, control: NSView? = nil, controlOnTop: Bool = false) {
        titleLabel = Self.wrappingLabel(title, size: 13, color: .labelColor)
        self.control = control
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let padding = SettingsStyle.cardPadding
        let inset = SettingsStyle.cardInset
        let gap: CGFloat = 12
        let gapBeforeControl = control == nil ? 0 : gap

        // Text column
        var leading = leadingAnchor
        var leadingInset = inset
        if let icon {
            icon.translatesAutoresizingMaskIntoConstraints = false
            addSubview(icon)
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
                icon.topAnchor.constraint(equalTo: topAnchor, constant: padding + 1),
                icon.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -padding)
            ])
            leading = icon.trailingAnchor
            leadingInset = gap
        }

        let trailing = NSLayoutGuide()
        addLayoutGuide(trailing)
        trailing.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset).isActive = true

        addSubview(titleLabel)
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: padding),
            titleLabel.leadingAnchor.constraint(equalTo: leading, constant: leadingInset)
        ])
        if let badge {
            badge.translatesAutoresizingMaskIntoConstraints = false
            addSubview(badge)
            NSLayoutConstraint.activate([
                badge.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
                badge.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
                badge.trailingAnchor.constraint(lessThanOrEqualTo: trailing.leadingAnchor, constant: -gapBeforeControl)
            ])
        } else {
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailing.leadingAnchor, constant: -gapBeforeControl).isActive = true
        }

        var lastText: NSView = titleLabel
        if let subtitle {
            let label = Self.wrappingLabel(subtitle, size: 11, color: .secondaryLabelColor)
            // The subtitle takes the width the control leaves, not the reverse
            label.setContentHuggingPriority(.init(1), for: .horizontal)
            subtitleLabel = label
            addSubview(label)
            NSLayoutConstraint.activate([
                label.topAnchor.constraint(equalTo: lastText.bottomAnchor, constant: 2),
                label.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
                label.trailingAnchor.constraint(equalTo: trailing.leadingAnchor, constant: -gapBeforeControl)
            ])
            lastText = label
        }
        if let footer {
            footer.translatesAutoresizingMaskIntoConstraints = false
            addSubview(footer)
            NSLayoutConstraint.activate([
                footer.topAnchor.constraint(equalTo: lastText.bottomAnchor, constant: 6),
                footer.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor)
            ])
            lastText = footer
        }
        lastText.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -padding).isActive = true

        // Control column
        if let control {
            control.translatesAutoresizingMaskIntoConstraints = false
            control.setContentHuggingPriority(.defaultHigh, for: .horizontal)
            addSubview(control)
            let margin: CGFloat = control is SettingsPopUpButton ? 7 : 8
            NSLayoutConstraint.activate([
                control.leadingAnchor.constraint(equalTo: trailing.leadingAnchor),
                control.trailingAnchor.constraint(equalTo: trailing.trailingAnchor),
                control.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: margin),
                control.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -margin),
                controlOnTop
                    ? control.topAnchor.constraint(equalTo: titleLabel.topAnchor, constant: -2)
                    : control.centerYAnchor.constraint(equalTo: titleLabel.topAnchor, constant: 8)
            ])
        } else {
            trailing.widthAnchor.constraint(equalToConstant: 0).isActive = true
        }

        // As short as the text and the control allow
        let shortest = heightAnchor.constraint(equalToConstant: 0)
        shortest.priority = .init(1)
        let textOnTop = titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding)
        textOnTop.priority = .init(2)
        NSLayoutConstraint.activate([shortest, textOnTop])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        // Wrapped text needs to know its width to work out its height: the
        // width the constraints see, which is less than the label's frame.
        for label in [titleLabel, subtitleLabel].compactMap({ $0 }) where label.frame.width > 0 {
            let width = label.alignmentRect(forFrame: label.frame).width
            if label.preferredMaxLayoutWidth != width {
                label.preferredMaxLayoutWidth = width
            }
        }
        super.layout()
    }

    // MARK: - Clicking

    /// Ends a little before the control, so that missing it does nothing.
    override var hoverArea: NSRect {
        guard onClick != nil else { return .zero }
        return NSRect(x: 0, y: 0, width: control.map { $0.frame.minX - 8 } ?? bounds.width, height: bounds.height)
    }

    override func hoverChanged() { needsDisplay = true }

    /// Labels would keep the clicks to themselves.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit != nil && hoverArea.contains(convert(point, from: superview)) ? self : hit
    }

    private func isClickable(at event: NSEvent) -> Bool {
        hoverArea.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseDown(with event: NSEvent) {
        // Control-click opens the menu
        guard isClickable(at: event), !event.modifierFlags.contains(.control) else { return super.mouseDown(with: event) }
        isPressed = true
    }

    override func mouseDragged(with event: NSEvent) {
        if isPressed { isPressed = isClickable(at: event) }
    }

    override func mouseUp(with event: NSEvent) {
        guard isPressed else { return super.mouseUp(with: event) }
        isPressed = false
        onClick?()
    }

    private var highlight: NSBezierPath {
        let inset = SettingsStyle.highlightInset
        let radius = SettingsStyle.cardRadius - inset
        return NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), xRadius: radius, yRadius: radius)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isPressed || isHovered else { return }
        (isPressed ? SettingsStyle.pressedColor : SettingsStyle.hoverColor).setFill()
        highlight.fill()
    }

    // As with buttons, only while keyboard navigation is on
    override var acceptsFirstResponder: Bool { onClick != nil && NSApp.isFullKeyboardAccessEnabled }
    override var canBecomeKeyView: Bool { acceptsFirstResponder && super.canBecomeKeyView }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { highlight.fill() }

    override func keyDown(with event: NSEvent) {
        guard let onClick, event.charactersIgnoringModifiers == " " else { return super.keyDown(with: event) }
        onClick()
    }

    // A group, so that VoiceOver also finds the control in it
    override func isAccessibilityElement() -> Bool { onClick != nil }
    override func accessibilityRole() -> NSAccessibility.Role? { onClick == nil ? super.accessibilityRole() : .group }
    override func accessibilityLabel() -> String? { onClick == nil ? super.accessibilityLabel() : titleLabel.stringValue }

    override func accessibilityPerformPress() -> Bool {
        guard let onClick else { return false }
        onClick()
        return true
    }

    private static func wrappingLabel(_ text: String, size: CGFloat, color: NSColor) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.isSelectable = false
        label.font = .systemFont(ofSize: size)
        label.textColor = color
        label.translatesAutoresizingMaskIntoConstraints = false
        // Text gives way to the control, and wraps.
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        return label
    }

    // MARK: - Values

    /// Grey text for the control side of a row. Long values are shortened.
    static func valueLabel(_ text: String = "", monospaced: Bool = false) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = monospaced ? .monospacedSystemFont(ofSize: 11, weight: .regular) : .systemFont(ofSize: 13)
        label.textColor = .secondaryLabelColor
        label.alignment = .right
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.init(240), for: .horizontal)
        return label
    }

    /// Several controls side by side, level with each other.
    static func controls(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        stack.setHuggingPriority(.defaultHigh, for: .horizontal)
        return stack
    }
}
