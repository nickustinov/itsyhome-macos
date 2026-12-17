//
//  SentenceView.swift
//  macOSBridge
//
//  A sentence whose words can be controls
//

import AppKit

/// Lays text and controls out in lines, like words, and wraps them.
final class SentenceView: NSView {

    private static let spacing: CGFloat = 5
    private static let lineSpacing: CGFloat = 4
    private static let shortestLine: CGFloat = 22

    private let words: [NSView]

    override var isFlipped: Bool { true }

    init(_ words: [NSView]) {
        self.words = words
        super.init(frame: .zero)
        words.forEach(addSubview)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .vertical)
        setContentHuggingPriority(.defaultHigh, for: .vertical)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Plain text between the controls.
    static func text(_ string: String) -> NSTextField {
        let label = NSTextField(labelWithString: string)
        label.font = .systemFont(ofSize: 13)
        return label
    }

    private var height = SentenceView.shortestLine

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: height)
    }

    override func layout() {
        super.layout()
        var lines: [[(view: NSView, size: NSSize)]] = [[]]
        var x: CGFloat = 0
        for word in words where !word.isHidden {
            var size = word.fittingSize
            size.width = min(ceil(size.width), bounds.width)
            if x > 0, x + size.width > bounds.width {
                lines.append([])
                x = 0
            }
            lines[lines.count - 1].append((word, size))
            x += size.width + Self.spacing
        }

        var y: CGFloat = 0
        for line in lines {
            let lineHeight = max(Self.shortestLine, line.map(\.size.height).max() ?? 0)
            var x: CGFloat = 0
            for (view, size) in line {
                view.frame = NSRect(x: x, y: y + ((lineHeight - size.height) / 2).rounded(), width: size.width, height: size.height)
                x += size.width + Self.spacing
            }
            y += lineHeight + Self.lineSpacing
        }
        let newHeight = y - Self.lineSpacing
        if newHeight != height {
            height = newHeight
            invalidateIntrinsicContentSize()
        }
    }
}

// MARK: - Words that are controls

/// How a word that can be changed looks: tinted, in the link colour.
private enum WordStyle {

    static let height: CGFloat = 20
    private static let inset: CGFloat = 6

    static func attributes(isEnabled: Bool) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: isEnabled ? NSColor.linkColor : .tertiaryLabelColor,
            .paragraphStyle: style
        ]
    }

    static func size(_ title: String) -> NSSize {
        let width = (title as NSString).size(withAttributes: attributes(isEnabled: true)).width
        return NSSize(width: ceil(width) + 2 * inset, height: height)
    }

    static func draw(_ title: String, in bounds: NSRect, isEnabled: Bool, isHighlighted: Bool) {
        NSColor.controlAccentColor.withAlphaComponent(isHighlighted ? 0.28 : 0.14).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
        let textHeight = (title as NSString).size(withAttributes: attributes(isEnabled: isEnabled)).height
        (title as NSString).draw(
            in: NSRect(x: inset, y: (bounds.height - textHeight) / 2, width: bounds.width - 2 * inset, height: textHeight),
            withAttributes: attributes(isEnabled: isEnabled)
        )
    }

    static func drawFocusRing(_ bounds: NSRect) {
        NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
    }
}

/// A word that opens a menu.
final class WordPopUpButton: NSPopUpButton {

    init(_ items: [NSMenuItem], selected: NSMenuItem?, label: String) {
        super.init(frame: .zero, pullsDown: false)
        isBordered = false
        let menu = NSMenu()
        menu.autoenablesItems = false
        items.forEach(menu.addItem)
        self.menu = menu
        select(selected)
        setAccessibilityLabel(label)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var word: String { titleOfSelectedItem ?? "–" }

    /// A last item for what the menu doesn't have. It asks for it at this
    /// view, and isn't a choice itself: the word stays as it was.
    func addOther(_ ask: @escaping (NSView) -> Void) {
        let selected = selectedItem
        menu?.addItem(.separator())
        menu?.addItem(ClosureMenuItem(title: String(localized: "home_automations.editor.other", defaultValue: "Other…", bundle: .macOSBridge)) { [weak self] in
            guard let self else { return }
            self.select(selected)
            ask(self)
        })
    }

    /// As wide as drawn; a pop-up button's own bezel would add space.
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }
    override var intrinsicContentSize: NSSize { WordStyle.size(word) }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { WordStyle.drawFocusRing(bounds) }

    override func draw(_ dirtyRect: NSRect) {
        WordStyle.draw(word, in: bounds, isEnabled: isEnabled, isHighlighted: isHighlighted)
    }
}

/// A word that does something when clicked.
final class WordButton: NSButton {

    private let handler: (NSView) -> Void

    init(_ title: String, handler: @escaping (NSView) -> Void) {
        self.handler = handler
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        target = self
        action = #selector(clicked)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func clicked() { handler(self) }

    override var intrinsicContentSize: NSSize { WordStyle.size(title) }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { WordStyle.drawFocusRing(bounds) }

    override func draw(_ dirtyRect: NSRect) {
        WordStyle.draw(title, in: bounds, isEnabled: isEnabled, isHighlighted: isHighlighted)
    }
}

/// Link-coloured text that does something when clicked, such as "+ Add".
final class TextButton: NSButton {

    private let handler: (NSView) -> Void

    init(_ title: String, handler: @escaping (NSView) -> Void) {
        self.handler = handler
        super.init(frame: .zero)
        isBordered = false
        attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: NSColor.linkColor, .font: NSFont.systemFont(ofSize: 13)])
        target = self
        action = #selector(clicked)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func clicked() { handler(self) }
}

/// A number with its unit. Return or leaving the field takes it over.
final class NumberWord: NSStackView, NSTextFieldDelegate {

    let field = NSTextField()
    private let unit: DeviceFeature.Unit
    private let range: ClosedRange<Double>?
    private var value: Double
    private let onChange: (Double) -> Void
    /// Keeps a slider next to it in step.
    var onShow: ((Double) -> Void)?

    /// - Parameters:
    ///   - value: as HomeKit stores it.
    ///   - range: what the device takes.
    init(_ value: Double, unit: DeviceFeature.Unit, range: ClosedRange<Double>?, label: String, onChange: @escaping (Double) -> Void) {
        self.value = value
        self.unit = unit
        self.range = range
        self.onChange = onChange
        super.init(frame: .zero)
        orientation = .horizontal
        spacing = 3

        field.font = .systemFont(ofSize: 13)
        field.alignment = .right
        field.bezelStyle = .roundedBezel
        field.controlSize = .small
        field.delegate = self
        field.setAccessibilityLabel(label)
        field.widthAnchor.constraint(equalToConstant: 52).isActive = true
        show()
        addArrangedSubview(field)
        if !unit.symbol.isEmpty {
            addArrangedSubview(SentenceView.text(unit.symbol))
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1)).grouping(.never)

    func show(_ newValue: Double) {
        value = newValue
        show()
    }

    private func show() {
        field.stringValue = unit.shown(value).formatted(Self.format)
        onShow?(value)
    }

    /// Anything that isn't a number is put back.
    func commit() {
        guard let typed = try? Double(field.stringValue, format: Self.format) else { return show() }
        guard typed.formatted(Self.format) != unit.shown(value).formatted(Self.format) else { return show() }
        let stored = unit.stored(typed)
        value = range.map { min(max(stored, $0.lowerBound), $0.upperBound) } ?? stored
        show()
        onChange(value)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commit()
    }

    /// Return would otherwise press the sheet's default button.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
        commit()
        return true
    }
}

/// A time of day.
final class TimeWord: NSDatePicker {

    private let onChange: (HomeAutomation.ClockTime) -> Void

    init(_ time: HomeAutomation.ClockTime, label: String, onChange: @escaping (HomeAutomation.ClockTime) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        datePickerStyle = .textFieldAndStepper
        datePickerElements = .hourMinute
        controlSize = .small
        dateValue = Calendar.current.date(from: time.components) ?? Date()
        setAccessibilityLabel(label)
        target = self
        action = #selector(changed)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func changed() {
        let components = Calendar.current.dateComponents([.hour, .minute], from: dateValue)
        onChange(.init(hour: components.hour ?? 0, minute: components.minute ?? 0))
    }
}

/// The colour a light is set to.
final class ColorWord: NSColorWell {

    private let onChange: (_ hue: Double, _ saturation: Double) -> Void

    init(hue: Double, saturation: Double, label: String, onChange: @escaping (_ hue: Double, _ saturation: Double) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        colorWellStyle = .minimal
        supportsAlpha = false
        color = NSColor(hue: hue / 360, saturation: saturation / 100, brightness: 1, alpha: 1)
        setAccessibilityLabel(label)
        widthAnchor.constraint(equalToConstant: 38).isActive = true
        heightAnchor.constraint(equalToConstant: 20).isActive = true
        target = self
        action = #selector(changed)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func changed() {
        guard let rgb = color.usingColorSpace(.sRGB) else { return }
        onChange((rgb.hueComponent * 360).rounded(), (rgb.saturationComponent * 100).rounded())
    }
}
