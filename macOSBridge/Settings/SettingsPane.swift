//
//  SettingsPane.swift
//  macOSBridge
//
//  Base class for the settings panes: a column of cards and section headers
//

import AppKit

/// A pane that shows something from the home.
protocol HomeDataPane: NSView {
    func configure(with data: MenuData)
}

class SettingsPane: NSView {

    let stackView = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        stackView.orientation = .vertical
        stackView.spacing = SettingsStyle.cardSpacing
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Building blocks

    /// Adds a view as wide as the pane.
    func addFullWidth(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        stackView.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }

    @discardableResult
    func addCard(_ rows: [NSView]) -> SettingsCardView {
        let card = SettingsCardView(rows: rows)
        addFullWidth(card)
        return card
    }

    /// - Parameter isFirst: whether nothing is above the header in the window.
    @discardableResult
    func addHeader(_ title: String, note: String? = nil, isFirst: Bool = false) -> SettingsSectionHeader {
        let header = SettingsSectionHeader(title: title, note: note, isFirst: isFirst)
        addFullWidth(header)
        return header
    }

    /// Buttons under a card, at its right edge.
    @discardableResult
    func addButtons(_ buttons: [NSButton]) -> NSView {
        let row = NSView()
        let stack = SettingsRow.controls(buttons)
        stack.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: row.topAnchor),
            stack.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            stack.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: row.leadingAnchor)
        ])
        addFullWidth(row)
        return row
    }

    func addProBannerIfNeeded() {
        guard !ProStatusCache.shared.isPro else { return }
        addFullWidth(ProBannerView())
    }

    func button(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        return button
    }

    /// The first row of a pane with one main switch: the section's icon, what
    /// it does, and a larger switch.
    func mainSwitchRow(
        for section: SettingsSection,
        title: String,
        subtitle: String,
        footer: NSView? = nil,
        control: NSSwitch,
        action: Selector
    ) -> SettingsRow {
        control.controlSize = .small
        control.target = self
        control.action = action
        return SettingsRow(icon: SettingsIconTile(section: section, size: 26), title: title, subtitle: subtitle, footer: footer, control: control)
    }

    func switchRow(_ title: String, badge: NSView? = nil, subtitle: String? = nil, control: NSSwitch, action: Selector) -> SettingsRow {
        control.controlSize = .mini
        control.target = self
        control.action = action
        return SettingsRow(title: title, badge: badge, subtitle: subtitle, control: control)
    }

    func popUpRow(_ title: String, subtitle: String? = nil, control: SettingsPopUpButton, action: Selector? = nil) -> SettingsRow {
        control.target = self
        control.action = action
        return SettingsRow(title: title, subtitle: subtitle, control: control)
    }

    func fieldRow(_ title: String, subtitle: String? = nil, field: NSTextField, placeholder: String, width: CGFloat = 260) -> SettingsRow {
        field.placeholderString = placeholder
        field.bezelStyle = .roundedBezel
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
        return SettingsRow(title: title, subtitle: subtitle, control: field)
    }

    /// A URL or command with a button that copies it.
    func exampleRow(_ title: String, example: CopyableExample) -> SettingsRow {
        SettingsRow(title: title, control: example)
    }

    /// Grey text filling a row, such as "No rules configured."
    func noteRow(_ text: String) -> SettingsRow {
        let row = SettingsRow(title: text)
        row.titleLabel.textColor = .secondaryLabelColor
        return row
    }

    func iconButton(_ icon: String, label: String, action: Selector, id: UUID) -> NSButton {
        let button = NSButton(title: "", target: self, action: action)
        button.image = PhosphorIcon.regular(icon)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyUpOrDown
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.identifier = NSUserInterfaceItemIdentifier(id.uuidString)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 18).isActive = true
        button.heightAnchor.constraint(equalToConstant: 18).isActive = true
        return button
    }

    func createLabel(_ text: String, style: LabelStyle = .body) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        switch style {
        case .title:
            label.font = .systemFont(ofSize: 22, weight: .bold)
        case .subtitle:
            label.font = .systemFont(ofSize: 13)
            label.textColor = .secondaryLabelColor
        case .body:
            label.font = .systemFont(ofSize: 13)
        case .caption:
            label.font = .systemFont(ofSize: 11)
            label.textColor = .secondaryLabelColor
        case .sectionHeader:
            label.font = .systemFont(ofSize: 13, weight: .bold)
        }
        return label
    }

    enum LabelStyle {
        case title, subtitle, body, caption, sectionHeader
    }
}

// MARK: - Section header

/// Bold title above a card, in line with the card's text, with an optional
/// note under it.
final class SettingsSectionHeader: NSView {

    private let titleLabel: NSTextField

    var title: String {
        get { titleLabel.stringValue }
        set { titleLabel.stringValue = newValue }
    }

    init(title: String, note: String?, isFirst: Bool) {
        titleLabel = NSTextField(labelWithString: title)
        super.init(frame: .zero)

        titleLabel.font = .systemFont(ofSize: 13, weight: .bold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        let padding = SettingsStyle.cardPadding
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: isFirst ? 0 : SettingsStyle.headerTopInset),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -padding)
        ])

        var last: NSView = titleLabel
        if let note {
            let noteLabel = NSTextField(wrappingLabelWithString: note)
            noteLabel.isSelectable = false
            noteLabel.font = .systemFont(ofSize: 11)
            noteLabel.textColor = .secondaryLabelColor
            noteLabel.preferredMaxLayoutWidth = SettingsStyle.contentWidth - 2 * (SettingsStyle.paneInset + padding)
            noteLabel.translatesAutoresizingMaskIntoConstraints = false
            addSubview(noteLabel)
            NSLayoutConstraint.activate([
                noteLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
                noteLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
                noteLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding)
            ])
            last = noteLabel
        }
        last.bottomAnchor.constraint(equalTo: bottomAnchor).isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - Link

/// Text in the link colour that opens a web page.
final class LinkButton: NSButton {

    private let url: URL

    init(title: String, url: URL, fontSize: CGFloat = 13) {
        self.url = url
        super.init(frame: .zero)
        isBordered = false
        attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: NSColor.linkColor,
            .font: NSFont.systemFont(ofSize: fontSize)
        ])
        target = self
        action = #selector(openLink)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    @objc private func openLink() {
        NSWorkspace.shared.open(url)
    }
}

// MARK: - Copyable example

/// Monospaced text with a button that copies it.
final class CopyableExample: NSStackView {

    private let label = SettingsRow.valueLabel(monospaced: true)
    private let copyButton = NSButton()

    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    init(text: String) {
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .centerY
        spacing = 8
        translatesAutoresizingMaskIntoConstraints = false

        label.stringValue = text
        label.isSelectable = true

        let copyTitle = String(localized: "common.copy", defaultValue: "Copy", bundle: .macOSBridge)
        copyButton.image = PhosphorIcon.regular("copy")
        copyButton.imagePosition = .imageOnly
        copyButton.imageScaling = .scaleProportionallyUpOrDown
        copyButton.isBordered = false
        copyButton.contentTintColor = .secondaryLabelColor
        copyButton.toolTip = copyTitle
        copyButton.setAccessibilityLabel(copyTitle)
        copyButton.target = self
        copyButton.action = #selector(copyText)
        copyButton.translatesAutoresizingMaskIntoConstraints = false
        copyButton.widthAnchor.constraint(equalToConstant: 18).isActive = true
        copyButton.heightAnchor.constraint(equalToConstant: 18).isActive = true

        addArrangedSubview(label)
        addArrangedSubview(copyButton)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Off while there's nothing to copy yet.
    var isCopyEnabled = true {
        didSet { copyButton.isEnabled = isCopyEnabled }
    }

    @objc private func copyText() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)

        copyButton.image = PhosphorIcon.regular("check")
        NSAccessibility.post(element: copyButton, notification: .announcementRequested, userInfo: [
            .announcement: String(localized: "common.copied", defaultValue: "Copied!", bundle: .macOSBridge)
        ])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.copyButton.image = PhosphorIcon.regular("copy")
        }
    }
}

// MARK: - Pro banner

private final class ProBannerView: ProTintBoxView {

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        let iconView = NSImageView()
        iconView.image = PhosphorIcon.fill("lock")
        iconView.contentTintColor = .systemBlue
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        let label = NSTextField(wrappingLabelWithString: String(localized: "settings.pro.banner", defaultValue: "This feature is available to Itsyhome Pro subscribers.", bundle: .macOSBridge))
        label.isSelectable = false
        label.font = .systemFont(ofSize: 13)
        label.textColor = .labelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        let button = NSButton(title: String(localized: "settings.pro.get_pro_button", defaultValue: "Get Pro", bundle: .macOSBridge), target: self, action: #selector(getProTapped))
        button.bezelStyle = .rounded
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: 44),

            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 10),
            label.trailingAnchor.constraint(lessThanOrEqualTo: button.leadingAnchor, constant: -8),

            button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SettingsStyle.cardPadding),
            button.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func getProTapped() {
        SettingsWindowController.shared.open(.general)
    }
}
