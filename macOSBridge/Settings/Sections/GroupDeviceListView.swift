//
//  GroupDeviceListView.swift
//  macOSBridge
//
//  Search field, filter and checklist for the devices of a group
//

import AppKit

final class GroupDeviceListView: NSView, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {

    private enum Row {
        case room(String)
        case device(ServiceData)
    }

    private(set) var picker: GroupDevicePicker
    private let isEditable: Bool
    private var rows: [Row] = []

    let searchField = NSSearchField()
    let tableView = NSTableView()
    private let filterPopup = SettingsPopUpButton()
    private let countLabel = NSTextField(labelWithString: "")
    private let emptyLabel = NSTextField(labelWithString: String(localized: "menu.no_devices", defaultValue: "No devices found", bundle: .macOSBridge))

    /// Called when a device is picked or unpicked.
    var onChange: (() -> Void)?

    init(picker: GroupDevicePicker, isEditable: Bool) {
        self.picker = picker
        self.isEditable = isEditable
        super.init(frame: .zero)
        setupViews()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Setup

    private func setupViews() {
        let header = SettingsSectionHeader(title: String(localized: "group.select_devices", defaultValue: "Select devices", bundle: .macOSBridge), note: nil, isFirst: true)
        countLabel.font = .systemFont(ofSize: 11)
        countLabel.textColor = .secondaryLabelColor

        searchField.placeholderString = String(localized: "group.search_placeholder", defaultValue: "Search by name or room", bundle: .macOSBridge)
        searchField.delegate = self
        searchField.setContentHuggingPriority(.init(1), for: .horizontal)

        addFilter(.all, title: String(localized: "group.filter_all", defaultValue: "All devices", bundle: .macOSBridge))
        addFilter(.selected, title: String(localized: "group.filter_selected", defaultValue: "Selected", bundle: .macOSBridge))
        if !picker.kinds.isEmpty {
            filterPopup.menu?.addItem(.separator())
        }
        for kind in picker.kinds {
            addFilter(.kind(kind), title: AutoGroups.name(forKey: kind))
        }
        filterPopup.target = self
        filterPopup.action = #selector(filterChanged)

        tableView.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("device")))
        tableView.headerView = nil
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.intercellSpacing = .zero
        tableView.selectionHighlightStyle = .none
        tableView.refusesFirstResponder = true // the checkboxes take the keyboard
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(rowClicked)

        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.wantsLayer = true
        scrollView.layer?.cornerRadius = SettingsStyle.cardRadius
        scrollView.layer?.masksToBounds = true

        emptyLabel.textColor = .secondaryLabelColor

        let box = CardBoxView()
        for view in [header, countLabel, searchField, filterPopup, box] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        for view in [scrollView, emptyLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(view)
        }

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor),
            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            countLabel.leadingAnchor.constraint(greaterThanOrEqualTo: header.trailingAnchor),
            countLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SettingsStyle.cardPadding),
            countLabel.bottomAnchor.constraint(equalTo: header.bottomAnchor),

            searchField.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            searchField.leadingAnchor.constraint(equalTo: leadingAnchor),
            filterPopup.leadingAnchor.constraint(equalTo: searchField.trailingAnchor, constant: 8),
            filterPopup.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
            filterPopup.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),

            box.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: SettingsStyle.cardSpacing),
            box.leadingAnchor.constraint(equalTo: leadingAnchor),
            box.trailingAnchor.constraint(equalTo: trailingAnchor),
            box.bottomAnchor.constraint(equalTo: bottomAnchor),

            scrollView.topAnchor.constraint(equalTo: box.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            emptyLabel.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: box.centerYAnchor)
        ])
    }

    private func addFilter(_ filter: GroupDevicePicker.Filter, title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.representedObject = filter
        filterPopup.menu?.addItem(item)
    }

    // MARK: - Content

    /// Follows the group's room, and Apple Home's one-room rule.
    func setRoom(_ roomId: String?, isLimitedToRoom: Bool) {
        picker.roomId = roomId
        picker.isLimitedToRoom = isLimitedToRoom
        reload()
    }

    private func reload() {
        rows = picker.sections.flatMap { section in
            [Row.room(section.roomName ?? String(localized: "menu.other", defaultValue: "Other", bundle: .macOSBridge))]
                + section.services.map(Row.device)
        }
        tableView.reloadData()
        if !rows.isEmpty {
            tableView.scrollRowToVisible(0)
        }
        emptyLabel.isHidden = !rows.isEmpty
        updateCount()
    }

    private func updateCount() {
        let count = picker.selectedCount
        countLabel.stringValue = String(localized: "group.selected_count", defaultValue: "\(count) selected", bundle: .macOSBridge)
    }

    // MARK: - Picking

    /// The row stays where it is, even if it no longer passes the filter.
    func toggle(_ id: String) {
        picker.toggle(id)
        if let row = rows.firstIndex(where: { if case .device(let service) = $0 { service.uniqueIdentifier == id } else { false } }) {
            let view = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? GroupDeviceRowView
            view?.checkbox.state = picker.isSelected(id) ? .on : .off
        }
        updateCount()
        onChange?()
    }

    @objc private func rowClicked() {
        guard isEditable, rows.indices.contains(tableView.clickedRow),
              case .device(let service) = rows[tableView.clickedRow] else { return }
        toggle(service.uniqueIdentifier)
    }

    @objc private func checkboxClicked(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        toggle(id)
    }

    // MARK: - Search and filter

    @objc private func filterChanged() {
        picker.filter = filterPopup.selectedItem?.representedObject as? GroupDevicePicker.Filter ?? .all
        reload()
    }

    func controlTextDidChange(_ obj: Notification) {
        picker.query = searchField.stringValue
        reload()
    }

    /// Return would otherwise press the sheet's default button.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        commandSelector == #selector(NSResponder.insertNewline(_:))
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if case .room = rows[row] { return 28 }
        return 32
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        false
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .room(let name):
            return GroupRoomRowView(name: name, hasHairline: row > 0)
        case .device(let service):
            let view = GroupDeviceRowView(service: service, isSelected: picker.isSelected(service.uniqueIdentifier), isEnabled: isEditable)
            view.checkbox.target = self
            view.checkbox.action = #selector(checkboxClicked(_:))
            return view
        }
    }
}

// MARK: - Rows

private final class GroupRoomRowView: NSView {

    private let hasHairline: Bool

    init(name: String, hasHairline: Bool) {
        self.hasHairline = hasHairline
        super.init(frame: .zero)

        let label = NSTextField(labelWithString: name)
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsStyle.cardPadding),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -SettingsStyle.cardPadding),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard hasHairline else { return }
        SettingsStyle.separatorColor.setFill()
        NSRect(x: SettingsStyle.cardPadding, y: bounds.maxY - 1, width: bounds.width - 2 * SettingsStyle.cardPadding, height: 1).fill(using: .sourceOver)
    }
}

private final class GroupDeviceRowView: NSView {

    let checkbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)

    init(service: ServiceData, isSelected: Bool, isEnabled: Bool) {
        super.init(frame: .zero)

        checkbox.state = isSelected ? .on : .off
        checkbox.isEnabled = isEnabled
        checkbox.identifier = NSUserInterfaceItemIdentifier(service.uniqueIdentifier)
        checkbox.setAccessibilityLabel(service.name)

        let icon = NSImageView()
        icon.image = IconResolver.icon(for: service)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.contentTintColor = .secondaryLabelColor

        let label = NSTextField(labelWithString: service.name)
        label.font = .systemFont(ofSize: 13)
        label.textColor = isEnabled ? .labelColor : .tertiaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        for view in [checkbox, icon, label] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            checkbox.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsStyle.cardPadding),
            icon.leadingAnchor.constraint(equalTo: checkbox.trailingAnchor, constant: 8),
            icon.widthAnchor.constraint(equalToConstant: AccessoryRowLayout.iconSize),
            icon.heightAnchor.constraint(equalToConstant: AccessoryRowLayout.iconSize),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: AccessoryRowLayout.spacing),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -SettingsStyle.cardPadding)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
