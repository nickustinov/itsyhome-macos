//
//  DescribeField.swift
//  macOSBridge
//
//  Field to type or say a sentence in
//

import AppKit

final class DescribeField: NSView, NSTextFieldDelegate {

    enum State {
        case idle
        /// The microphone starts, or a language is downloaded.
        case preparing
        case listening
        /// The sentence is being read.
        case reading
    }

    /// How long a silence ends what is said.
    private static let silence: TimeInterval = 1.8

    let field = FocusReportingTextField()
    private(set) var microphoneButton: DescribeButton!
    private(set) var sendButton: DescribeButton!
    private let spinner = NSProgressIndicator()
    /// Under the field, for what can't be done.
    let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let hint: String

    private let writer: SpeechWriter?
    /// How long it waits for the first word.
    private let patience: TimeInterval
    private var listening: Task<Void, Never>?
    private var silenceTimer: Timer?

    var onSubmit: ((String) -> Void)?
    /// True once it's clicked or tabbed into, false once it's left.
    var onFocusChange: ((Bool) -> Void)? {
        get { field.onFocusChange }
        set { field.onFocusChange = newValue }
    }

    var state = State.idle {
        didSet { showState() }
    }

    /// - Parameters:
    ///   - hint: what the line under it says.
    ///   - writer: nil where the Mac can't listen.
    init(placeholder: String, hint: String, writer: SpeechWriter?, patience: TimeInterval = 10) {
        self.hint = hint
        self.writer = writer
        self.patience = patience
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        self.placeholder = placeholder
        setupContent()
        showState()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Off while the page can't be used, such as without Pro.
    var isEnabled = true {
        didSet { showState() }
    }

    var placeholder: String {
        get { field.placeholderString ?? "" }
        set { field.placeholderString = newValue }
    }

    // MARK: - Layout

    private func setupContent() {
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 14)
        field.lineBreakMode = .byWordWrapping
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.delegate = self
        field.setAccessibilityLabel(String(localized: "describe.field", defaultValue: "Describe an automation", bundle: .macOSBridge))
        field.setContentHuggingPriority(.init(1), for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        microphoneButton = iconButton(label: String(localized: "describe.dictate", defaultValue: "Dictate", bundle: .macOSBridge), action: #selector(microphoneTapped))
        microphoneButton.isHidden = writer == nil
        sendButton = iconButton(label: String(localized: "describe.send", defaultValue: "Read the sentence", bundle: .macOSBridge), action: #selector(submit))
        sendButton.setIcon(PhosphorIcon.regular("arrow-up"))
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false

        let box = DescribeBoxView()
        let row = NSStackView(views: [field, spinner, microphoneButton, sendButton])
        row.spacing = 4
        row.alignment = .centerY
        row.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 6)
        row.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(row)

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.isSelectable = false
        for view in [box, statusLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.leadingAnchor.constraint(equalTo: leadingAnchor).isActive = true
            view.trailingAnchor.constraint(equalTo: trailingAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            box.topAnchor.constraint(equalTo: topAnchor),
            box.heightAnchor.constraint(greaterThanOrEqualToConstant: 36),
            row.topAnchor.constraint(equalTo: box.topAnchor),
            row.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            field.heightAnchor.constraint(lessThanOrEqualTo: box.heightAnchor, constant: -14),
            row.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            statusLabel.topAnchor.constraint(equalTo: box.bottomAnchor, constant: 6),
            statusLabel.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    private func iconButton(label: String, action: Selector) -> DescribeButton {
        let button = DescribeButton(title: "", target: self, action: action)
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.widthAnchor.constraint(equalToConstant: 26).isActive = true
        button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return button
    }

    override func layout() {
        super.layout()
        // A long sentence wraps, and the field grows with it
        for label in [field, statusLabel] where label.preferredMaxLayoutWidth != label.frame.width {
            label.preferredMaxLayoutWidth = label.frame.width
        }
        super.layout()
    }

    // MARK: - State

    private func showState() {
        let isListening = state == .listening || state == .preparing
        microphoneButton.setIcon(isListening ? PhosphorIcon.fill("stop") : PhosphorIcon.regular("microphone"))
        microphoneButton.fill = state == .listening ? .systemRed : nil
        sendButton.isHidden = isListening
        field.isEnabled = isEnabled && state != .reading
        microphoneButton.isEnabled = isEnabled && state != .reading
        alphaValue = isEnabled ? 1 : 0.5
        showSend()
        if state == .reading || state == .preparing { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        switch state {
        case .listening: show(String(localized: "describe.listening", defaultValue: "Listening…", bundle: .macOSBridge))
        case .preparing: show(String(localized: "describe.preparing", defaultValue: "Getting ready to listen…", bundle: .macOSBridge))
        case .idle, .reading: show(hint)
        }
    }

    private func showSend() {
        let isReady = state == .idle && !field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        sendButton.isEnabled = isReady
        sendButton.fill = isReady ? .controlAccentColor : nil
    }

    private func show(_ text: String, isError: Bool = false) {
        statusLabel.stringValue = text
        statusLabel.textColor = isError ? .systemOrange : .secondaryLabelColor
    }

    func showError(_ text: String) {
        show(text, isError: true)
    }

    // MARK: - Typing

    func controlTextDidChange(_ obj: Notification) {
        field.invalidateIntrinsicContentSize()
        showSend()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            if state == .listening { finishListening() } else { submit() }
            return true
        case #selector(NSResponder.cancelOperation(_:)) where state == .listening || state == .preparing:
            cancelListening()
            return true
        default:
            return false
        }
    }

    @objc private func submit() {
        let sentence = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard state == .idle, !sentence.isEmpty else { return }
        onSubmit?(sentence)
    }

    func setText(_ text: String) {
        field.stringValue = text
        field.invalidateIntrinsicContentSize()
        showSend()
    }

    // MARK: - Speaking

    @objc private func microphoneTapped() {
        switch state {
        case .idle: startListening()
        case .listening: finishListening()
        case .preparing: cancelListening()
        case .reading: break
        }
    }

    private func startListening() {
        guard let writer else { return }
        setText("")
        state = .preparing
        listening = Task { @MainActor [weak self] in
            do {
                try await writer.start(
                    onListening: { self?.hears() },
                    onText: { self?.heard($0) }
                )
            } catch {
                guard !Task.isCancelled else { return }
                self?.state = .idle
                self?.showError(Self.text(error))
            }
        }
    }

    private func hears() {
        guard state == .preparing else { return }
        state = .listening
        finishListening(after: patience)
    }

    private func heard(_ text: String) {
        guard state == .listening, text != field.stringValue else { return }
        setText(text)
        finishListening(after: Self.silence)
    }

    private func finishListening(after silence: TimeInterval) {
        silenceTimer?.invalidate()
        silenceTimer = .scheduledTimer(withTimeInterval: silence, repeats: false) { [weak self] _ in self?.finishListening() }
    }

    /// What was said is taken over.
    private func finishListening() {
        guard state == .listening else { return }
        endListening { [weak self] in self?.submit() }
    }

    private func cancelListening() {
        listening?.cancel()
        endListening { [weak self] in self?.setText("") }
    }

    private func endListening(then: @escaping () -> Void) {
        silenceTimer?.invalidate()
        Task { @MainActor [weak self, writer] in
            await writer?.stop() // the last words still come in
            self?.state = .idle
            then()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil, state == .listening || state == .preparing { cancelListening() }
    }

    private static func text(_ error: Error) -> String {
        switch error as? DictationError {
        case .noMicrophoneAccess?:
            return String(localized: "describe.error.access", defaultValue: "Itsyhome isn't allowed to use the microphone. You can change that in System Settings → Privacy & Security → Microphone.", bundle: .macOSBridge)
        case .unsupportedLanguage?:
            return String(localized: "describe.error.language", defaultValue: "This Mac can't write down your language.", bundle: .macOSBridge)
        case .noMicrophone?:
            return String(localized: "describe.error.no_microphone", defaultValue: "No microphone was found.", bundle: .macOSBridge)
        case nil:
            return error.localizedDescription
        }
    }
}

/// Says when it's clicked or tabbed into, and when it's left.
final class FocusReportingTextField: NSTextField {

    var onFocusChange: ((Bool) -> Void)?

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocusChange?(true) }
        return became
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        onFocusChange?(false)
    }
}

/// The card around the field, with what belongs to it.
final class DescribeCard: CardBoxView {

    init(_ views: [NSView], spacing: CGFloat = 8) {
        super.init(frame: .zero)
        let content = NSStackView(views: views)
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = spacing
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        let inset: CGFloat = 12
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor, constant: inset),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -inset),
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset)
        ] + views.map { $0.widthAnchor.constraint(equalTo: content.widthAnchor) })
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// A sentence to try, as a pill quieter than the field above it. It gets
/// stronger under the pointer, to show it can be clicked.
final class ExampleButton: NSButton {

    private let handler: () -> Void
    private let sentence: String
    private var isHovered = false {
        didSet { showLook() }
    }

    init(_ sentence: String, handler: @escaping () -> Void) {
        self.handler = handler
        self.sentence = sentence
        super.init(frame: .zero)
        isBordered = false
        toolTip = sentence
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        target = self
        action = #selector(clicked)
        showLook()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func clicked() { handler() }

    private func showLook() {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = .center
        attributedTitle = NSAttributedString(string: sentence, attributes: [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: isHovered ? NSColor.labelColor : NSColor.secondaryLabelColor,
            .paragraphStyle: style
        ])
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override var intrinsicContentSize: NSSize {
        NSSize(width: super.intrinsicContentSize.width + 20, height: 24)
    }

    override func draw(_ dirtyRect: NSRect) {
        let fill = isHighlighted ? SettingsStyle.pressedColor : isHovered ? SettingsStyle.hoverColor : NSColor.quinarySystemFill
        fill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        super.draw(dirtyRect)
    }
}

/// The white field in the card.
private final class DescribeBoxView: NSView {

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        NSColor.textBackgroundColor.setFill()
        shape.fill()
        NSColor.separatorColor.setStroke()
        shape.stroke()
    }
}

/// An icon, on a coloured circle when it's the thing to click.
final class DescribeButton: NSButton {

    private static let iconSize = NSSize(width: 18, height: 18)

    /// Nil for a quiet one.
    var fill: NSColor? {
        didSet {
            contentTintColor = fill == nil ? .secondaryLabelColor : .white
            needsDisplay = true
        }
    }

    func setIcon(_ icon: NSImage?) {
        // Others use the same image in other sizes
        let icon = icon?.copy() as? NSImage
        icon?.size = Self.iconSize
        image = icon
    }

    override func draw(_ dirtyRect: NSRect) {
        if let fill {
            fill.setFill()
            NSBezierPath(ovalIn: bounds).fill()
        }
        super.draw(dirtyRect)
    }
}
