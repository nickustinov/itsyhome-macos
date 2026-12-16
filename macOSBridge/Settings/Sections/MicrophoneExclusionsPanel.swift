//
//  MicrophoneExclusionsPanel.swift
//  macOSBridge
//
//  Sheet with the apps and audio devices the microphone sensor ignores
//

import AppKit

final class MicrophoneExclusionsPanel: SettingsPane, NSTextFieldDelegate {

    private static let width: CGFloat = 500
    private static let tallestList: CGFloat = 300

    private var listCard: SettingsCardView!
    private let field = NSTextField()
    private var addButton: NSButton!
    private(set) var restoreDefaultsButton: NSButton!

    private var title: String {
        String(localized: "settings.mac_sensors.excluded_header", defaultValue: "Excluded apps", bundle: .macOSBridge)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
        rebuildList()
        updateAddButton()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func makeSheet() -> NSWindow {
        let sheet = makeSheet(title: title, width: Self.width)
        sheet.initialFirstResponder = field
        return sheet
    }

    // MARK: - Layout

    private func setupContent() {
        addSheetTitle(title)
        addList()

        addButton = button(String(localized: "common.add", defaultValue: "Add", bundle: .macOSBridge), action: #selector(addTapped))
        field.placeholderString = String(localized: "settings.mac_sensors.exclusion_placeholder", defaultValue: "e.g. Krisp or BlackHole", bundle: .macOSBridge)
        field.bezelStyle = .roundedBezel
        field.delegate = self
        field.widthAnchor.constraint(equalToConstant: 170).isActive = true
        addCard([
            SettingsRow(
                title: String(localized: "settings.mac_sensors.exclusion_field_label", defaultValue: "App or device", bundle: .macOSBridge),
                subtitle: String(localized: "settings.mac_sensors.exclusion_field_subtitle", defaultValue: "Enter an app name, bundle identifier, or virtual audio device name.", bundle: .macOSBridge),
                control: SettingsRow.controls([field, addButton])
            )
        ])

        restoreDefaultsButton = button(restoreDefaultsTitle, action: #selector(restoreDefaults))
        let done = button(String(localized: "common.done", defaultValue: "Done", bundle: .macOSBridge), action: #selector(doneTapped))
        done.keyEquivalent = "\u{1b}"
        addLeadingButton(restoreDefaultsButton, to: addButtons([done]))
    }

    /// Scrolls once it is taller than the sheet should be.
    private func addList() {
        let listCard = SettingsCardView(rows: [])
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.wantsLayer = true
        scrollView.layer?.cornerRadius = SettingsStyle.cardRadius
        scrollView.layer?.masksToBounds = true
        scrollView.documentView = listCard
        addFullWidth(scrollView)

        let fitting = scrollView.heightAnchor.constraint(equalTo: listCard.heightAnchor)
        fitting.priority = .defaultHigh
        NSLayoutConstraint.activate([
            listCard.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            listCard.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            listCard.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            fitting,
            scrollView.heightAnchor.constraint(lessThanOrEqualToConstant: Self.tallestList)
        ])
        self.listCard = listCard
    }

    private var restoreDefaultsTitle: String {
        String(localized: "settings.mac_sensors.reset_exclusions_button", defaultValue: "Restore defaults", bundle: .macOSBridge)
    }

    // MARK: - List

    private func rebuildList() {
        let items = PreferencesManager.shared.macSensorExcludedApps
        restoreDefaultsButton.isEnabled = items != MacSensorExclusionMatcher.defaultExclusions
        listCard.setRows(items.isEmpty
            ? [noteRow(String(localized: "settings.mac_sensors.excluded_empty", defaultValue: "No excluded apps or devices.", bundle: .macOSBridge))]
            : items.enumerated().map(makeRow))
    }

    private func makeRow(index: Int, name: String) -> SettingsRow {
        let remove = iconButton(
            "x-circle",
            label: String(localized: "common.delete", defaultValue: "Delete", bundle: .macOSBridge),
            action: #selector(removeTapped(_:)),
            id: UUID()
        )
        remove.tag = index
        return SettingsRow(title: name, control: remove)
    }

    private func save(_ items: [String]) {
        PreferencesManager.shared.macSensorExcludedApps = items
        MacSensorsManager.shared.refreshConfiguration()
        rebuildList()
    }

    func add(_ text: String) {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let items = PreferencesManager.shared.macSensorExcludedApps
        guard !name.isEmpty, !items.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        save(items + [name])
    }

    // MARK: - Actions

    func controlTextDidChange(_ obj: Notification) {
        updateAddButton()
    }

    /// Return adds what's typed, and only closes the sheet when nothing is.
    private func updateAddButton() {
        let isEmpty = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        addButton.isEnabled = !isEmpty
        addButton.keyEquivalent = isEmpty ? "" : "\r"
    }

    @objc private func addTapped() {
        add(field.stringValue)
        field.stringValue = ""
        updateAddButton()
        window?.makeFirstResponder(field)
    }

    @objc private func removeTapped(_ sender: NSButton) {
        var items = PreferencesManager.shared.macSensorExcludedApps
        guard items.indices.contains(sender.tag) else { return }
        items.remove(at: sender.tag)
        save(items)
    }

    /// Asks first: the user's own entries can't be brought back.
    @objc private func restoreDefaults() {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "settings.mac_sensors.restore_alert.title", defaultValue: "Restore the default excluded apps?", bundle: .macOSBridge)
        alert.informativeText = String(localized: "settings.mac_sensors.restore_alert.message", defaultValue: "Apps and devices you added are removed from the list.", bundle: .macOSBridge)
        alert.addButton(withTitle: restoreDefaultsTitle).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge))
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            PreferencesManager.shared.resetMacSensorExcludedApps()
            MacSensorsManager.shared.refreshConfiguration()
            self?.rebuildList()
        }
    }

    @objc private func doneTapped() {
        closeSheet(.OK)
    }
}
