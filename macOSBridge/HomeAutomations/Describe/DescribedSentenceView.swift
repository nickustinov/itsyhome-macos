//
//  DescribedSentenceView.swift
//  macOSBridge
//
//  The sentence with its words coloured like the rows they became, and the
//  questions about it
//

import AppKit

extension DescribedPart.Section {
    var color: NSColor {
        switch self {
        case .triggers: return .systemBlue
        case .conditions: return .systemPurple
        case .actions: return .systemGreen
        }
    }
}

/// Painted with Core Text: NSLayoutManager paints nothing inside the Catalyst
/// app, though it does in its tests.
final class DescribedSentenceView: NSView {

    private static let font = NSFont.systemFont(ofSize: 14)
    private static let lineSpacing: CGFloat = 6
    /// Room for the background around the first and the last word.
    private static let inset = NSSize(width: 4, height: 2)

    private(set) var sentence = ""
    private var highlights: [(range: NSRange, color: NSColor)] = []
    private var lines: [CTLine] = []
    private var lineHeight: CGFloat = 0
    private var layoutWidth: CGFloat = 0

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// - Parameter doubts: the parts that are still to be settled.
    func show(_ sentence: String, parts: [DescribedPart], doubts: [DescribedPart]) {
        // Places count characters
        let characters = Array(sentence.precomposedStringWithCanonicalMapping)
        self.sentence = String(characters)
        highlights = parts.flatMap { part in
            let color = doubts.contains(part) ? NSColor.systemOrange : part.section.color
            return part.places.filter { $0.upperBound <= characters.count }.map { place in
                let start = String(characters[..<place.lowerBound]).utf16.count
                return (NSRange(location: start, length: String(characters[place]).utf16.count), color)
            }
        }
        setAccessibilityValue(self.sentence)
        breakLines()
    }

    // MARK: - Layout

    private func breakLines() {
        layoutWidth = bounds.width
        let available = layoutWidth > 0 ? layoutWidth - 2 * Self.inset.width : .greatestFiniteMagnitude
        let text = NSAttributedString(string: sentence, attributes: [
            .font: Self.font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ])
        let typesetter = CTTypesetterCreateWithAttributedString(text)
        lines = []
        var start = 0
        while start < text.length {
            let length = max(1, CTTypesetterSuggestLineBreak(typesetter, start, Double(available)))
            lines.append(CTTypesetterCreateLine(typesetter, CFRange(location: start, length: length)))
            start += length
        }
        lineHeight = lines.map { line in
            let (ascent, descent) = Self.height(of: line)
            return ceil(ascent + descent)
        }.max() ?? 0
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    private static func height(of line: CTLine) -> (ascent: CGFloat, descent: CGFloat) {
        var ascent: CGFloat = 0, descent: CGFloat = 0
        _ = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        return (ascent, descent)
    }

    override var intrinsicContentSize: NSSize {
        let count = CGFloat(lines.count)
        return NSSize(width: NSView.noIntrinsicMetric, height: count * lineHeight + max(0, count - 1) * Self.lineSpacing + 2 * Self.inset.height)
    }

    override func layout() {
        super.layout()
        if bounds.width != layoutWidth { breakLines() }
    }

    // MARK: - Painting

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let text = sentence as NSString
        for (index, line) in lines.enumerated() {
            let bottom = bounds.maxY - Self.inset.height - lineHeight - CGFloat(index) * (lineHeight + Self.lineSpacing)
            let range = CTLineGetStringRange(line)
            for highlight in highlights {
                var part = NSIntersectionRange(highlight.range, NSRange(location: range.location, length: range.length))
                // Not behind the space at the end of a line
                while part.length > 0, text.character(at: NSMaxRange(part) - 1) == 32 { part.length -= 1 }
                guard part.length > 0 else { continue }
                let left = CTLineGetOffsetForStringIndex(line, part.location, nil), right = CTLineGetOffsetForStringIndex(line, NSMaxRange(part), nil)
                let rect = NSRect(x: Self.inset.width + left - 2, y: bottom - 1, width: right - left + 4, height: lineHeight + 2)
                highlight.color.withAlphaComponent(0.22).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
            }
            NSColor.labelColor.setFill()
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: Self.inset.width, y: bottom + Self.height(of: line).descent)
            CTLineDraw(line, context)
        }
    }
}

/// A question about a part of the sentence, on orange.
final class DoubtRow: NSView {

    let messageLabel: NSTextField
    private(set) var buttons: [NSButton] = []
    private var handlers: [() -> Void] = []

    init(_ message: String, answers: [(title: String, handler: () -> Void)]) {
        messageLabel = NSTextField(wrappingLabelWithString: message)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        messageLabel.isSelectable = false
        messageLabel.font = .systemFont(ofSize: 13, weight: .medium)
        messageLabel.textColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .systemOrange : NSColor(srgbRed: 0.48, green: 0.25, blue: 0, alpha: 1)
        }
        handlers = answers.map(\.handler)
        buttons = answers.enumerated().map { index, answer in
            let button = NSButton(title: answer.title, target: self, action: #selector(answered(_:)))
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
            button.tag = index
            return button
        }

        let choices = SentenceView(buttons)
        let inset = SettingsStyle.cardInset
        for view in [messageLabel, choices] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset).isActive = true
            view.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset).isActive = true
        }
        NSLayoutConstraint.activate([
            messageLabel.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            choices.topAnchor.constraint(equalTo: messageLabel.bottomAnchor, constant: 7),
            choices.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -11)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func answered(_ sender: NSButton) {
        handlers[sender.tag]()
    }

    override func layout() {
        super.layout()
        if messageLabel.preferredMaxLayoutWidth != messageLabel.frame.width { messageLabel.preferredMaxLayoutWidth = messageLabel.frame.width }
        super.layout()
    }

    override func draw(_ dirtyRect: NSRect) {
        let inset = SettingsStyle.highlightInset
        let radius = SettingsStyle.cardRadius - inset
        NSColor.systemOrange.withAlphaComponent(0.16).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), xRadius: radius, yRadius: radius).fill()
    }
}
