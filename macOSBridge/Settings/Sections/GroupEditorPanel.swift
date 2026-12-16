//
//  GroupEditorPanel.swift
//  macOSBridge
//
//  Sheet for creating and editing device groups
//

import AppKit

final class GroupEditorPanel: SettingsPane, NSTextFieldDelegate {

    private static let width: CGFloat = 480
    private static let listHeight: CGFloat = 300
    private static let shortestListHeight: CGFloat = 160

    private let existingGroup: DeviceGroup?
    private let menuData: MenuData

    let nameField = NSTextField()
    let deviceList: GroupDeviceListView
    let saveButton = NSButton()
    private let roomPopup = SettingsPopUpButton()
    private let createInHomeSwitch = NSSwitch()
    private let groupSwitch = NSSwitch()
    private let submenuSwitch = NSSwitch()
    private var selectedRoomId: String?

    var onSave: ((DeviceGroup) -> Void)?
    var onDelete: ((DeviceGroup) -> Void)?
    var onHide: ((DeviceGroup) -> Void)?

    /// Apple Home keeps this group: its name and devices are everyone's.
    private var isHomeKitGroup: Bool { existingGroup?.isHomeKit == true }

    private var canChangeGroup: Bool { !isHomeKitGroup || menuData.canEditHome }

    private var createsInHome: Bool { createInHomeSwitch.state == .on }

    private var name: String { nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var title: String {
        existingGroup == nil
            ? String(localized: "group.create_title", defaultValue: "Create group", bundle: .macOSBridge)
            : String(localized: "group.edit_title", defaultValue: "Edit group", bundle: .macOSBridge)
    }

    init(group: DeviceGroup?, menuData: MenuData) {
        self.existingGroup = group
        self.menuData = menuData
        selectedRoomId = group?.roomId
        deviceList = GroupDeviceListView(
            picker: GroupDevicePicker(group: group, data: menuData),
            isEditable: group?.isHomeKit != true || menuData.canEditHome
        )
        super.init(frame: .zero)
        setupContent()
        updateDisplayOptionStates()
        updateSaveButton()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The sheet to show the editor in. The device list takes the height that
    /// is left, so on a small screen the buttons stay in view.
    func makeSheet() -> NSWindow {
        let sheet = NSWindow(contentRect: .zero, styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        sheet.isReleasedWhenClosed = false
        sheet.title = title

        let content = NSView()
        translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(self)
        let inset = SettingsStyle.paneInset
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.width - 2 * inset),
            topAnchor.constraint(equalTo: content.topAnchor, constant: inset),
            leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: inset),
            trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -inset),
            bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -inset)
        ])
        sheet.contentView = content

        let height = content.fittingSize.height
        let available = (NSScreen.main?.visibleFrame.height ?? height) - 2 * inset
        sheet.setContentSize(NSSize(width: Self.width, height: min(height, available)))
        sheet.initialFirstResponder = canChangeGroup ? nameField : deviceList.searchField
        return sheet
    }

    // MARK: - Content

    private func setupContent() {
        stackView.distribution = .fill

        let titleLabel = createLabel(title)
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        stackView.addArrangedSubview(titleLabel)

        if isHomeKitGroup {
            addCard([noteRow(homeKitNote)])
        }

        nameField.stringValue = existingGroup?.name ?? ""
        nameField.isEnabled = canChangeGroup
        nameField.delegate = self
        var groupRows = [
            fieldRow(
                String(localized: "group.name_label", defaultValue: "Group name", bundle: .macOSBridge),
                field: nameField,
                placeholder: String(localized: "group.name_placeholder", defaultValue: "e.g. All bedroom lights", bundle: .macOSBridge)
            ),
            popUpRow(String(localized: "group.room_label", defaultValue: "Room", bundle: .macOSBridge), control: roomPopup, action: #selector(roomChanged))
        ]
        fillRoomPopup()
        if existingGroup == nil, menuData.canEditHome {
            groupRows.append(switchRow(
                String(localized: "group.create_in_home", defaultValue: "Create in Apple Home", bundle: .macOSBridge),
                control: createInHomeSwitch,
                action: #selector(createInHomeToggled)
            ))
            createInHomeSwitch.isEnabled = false // until there's a room
        }
        addCard(groupRows)

        groupSwitch.state = existingGroup?.showGroupSwitch == false ? .off : .on
        submenuSwitch.state = existingGroup?.showAsSubmenu == true ? .on : .off
        addCard([
            switchRow(String(localized: "group.group_switch", defaultValue: "Group switch", bundle: .macOSBridge), control: groupSwitch, action: #selector(updateDisplayOptionStates)),
            switchRow(String(localized: "group.submenu", defaultValue: "Submenu", bundle: .macOSBridge), control: submenuSwitch, action: #selector(updateDisplayOptionStates))
        ])

        deviceList.onChange = { [weak self] in self?.updateSaveButton() }
        addFullWidth(deviceList)
        stackView.setCustomSpacing(SettingsStyle.headerTopInset, after: stackView.arrangedSubviews[stackView.arrangedSubviews.count - 2])
        stackView.setCustomSpacing(SettingsStyle.paneInset, after: deviceList)
        // Below windowSizeStayPut: the sheet's height decides, not the list's
        let height = deviceList.heightAnchor.constraint(equalToConstant: Self.listHeight)
        height.priority = .init(NSLayoutConstraint.Priority.windowSizeStayPut.rawValue - 1)
        NSLayoutConstraint.activate([height, deviceList.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.shortestListHeight)])

        setupButtons()
    }

    private func fillRoomPopup() {
        roomPopup.addItem(withTitle: String(localized: "group.no_room", defaultValue: "No room (global)", bundle: .macOSBridge))
        roomPopup.menu?.addItem(.separator())
        for room in menuData.rooms.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
            let item = NSMenuItem(title: room.name, action: nil, keyEquivalent: "")
            item.representedObject = room.uniqueIdentifier
            roomPopup.menu?.addItem(item)
            if room.uniqueIdentifier == selectedRoomId {
                roomPopup.select(item)
            }
        }
        roomPopup.isEnabled = !isHomeKitGroup // its devices' room
    }

    private func setupButtons() {
        let cancelButton = button(String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge), action: #selector(cancelTapped))
        cancelButton.keyEquivalent = "\u{1b}"

        saveButton.title = existingGroup == nil
            ? String(localized: "common.create", defaultValue: "Create", bundle: .macOSBridge)
            : String(localized: "common.save", defaultValue: "Save", bundle: .macOSBridge)
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"
        saveButton.target = self
        saveButton.action = #selector(saveTapped)
        let buttons = addButtons([cancelButton, saveButton])

        if existingGroup != nil, canChangeGroup {
            let deleteButton = button(String(localized: "common.delete", defaultValue: "Delete", bundle: .macOSBridge), action: #selector(deleteTapped))
            deleteButton.hasDestructiveAction = true
            deleteButton.translatesAutoresizingMaskIntoConstraints = false
            buttons.addSubview(deleteButton)
            NSLayoutConstraint.activate([
                deleteButton.leadingAnchor.constraint(equalTo: buttons.leadingAnchor),
                deleteButton.centerYAnchor.constraint(equalTo: buttons.centerYAnchor)
            ])
        }
    }

    private var homeKitNote: String {
        menuData.canEditHome
            ? String(localized: "group.homekit_note", defaultValue: "This group is kept in Apple Home. Changes to its name and devices apply for everyone in the home.", bundle: .macOSBridge)
            : String(localized: "group.homekit_read_only", defaultValue: "This group is kept in Apple Home. Only a home administrator can change its name and devices.", bundle: .macOSBridge)
    }

    // MARK: - Options

    @objc private func roomChanged() {
        selectedRoomId = roomPopup.selectedItem?.representedObject as? String
        // An Apple Home group needs a room
        createInHomeSwitch.isEnabled = selectedRoomId != nil
        if selectedRoomId == nil {
            createInHomeSwitch.state = .off
        }
        updateDeviceList()
    }

    @objc private func createInHomeToggled() {
        // Apple Home shows a group as one tile with its devices inside
        if createsInHome {
            submenuSwitch.state = .on
            updateDisplayOptionStates()
        }
        updateDeviceList()
    }

    private func updateDeviceList() {
        deviceList.setRoom(selectedRoomId, isLimitedToRoom: createsInHome)
        updateSaveButton()
    }

    /// One of the two must be on, or the group would show nothing.
    @objc private func updateDisplayOptionStates() {
        groupSwitch.isEnabled = submenuSwitch.state == .on
        submenuSwitch.isEnabled = groupSwitch.state == .on
    }

    func controlTextDidChange(_ obj: Notification) {
        updateSaveButton()
    }

    private func updateSaveButton() {
        saveButton.isEnabled = !name.isEmpty && !deviceList.picker.deviceIds.isEmpty
    }

    // MARK: - Buttons

    private func close(_ response: NSApplication.ModalResponse) {
        guard let sheet = window else { return }
        sheet.sheetParent?.endSheet(sheet, returnCode: response)
    }

    @objc private func cancelTapped() {
        close(.cancel)
    }

    @objc private func deleteTapped() {
        guard let group = existingGroup else { return }

        let alert = NSAlert()
        alert.messageText = String(localized: "alert.delete_group.title", defaultValue: "Delete group?", bundle: .macOSBridge)
        alert.informativeText = group.isHomeKit
            ? String(localized: "alert.delete_homekit_group.message", defaultValue: "\"\(group.name)\" will be deleted from Apple Home for everyone. Hiding it only affects Itsyhome.", bundle: .macOSBridge)
            : String(localized: "alert.delete_group.message", defaultValue: "Are you sure you want to delete \"\(group.name)\"? This cannot be undone.", bundle: .macOSBridge)
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "common.delete", defaultValue: "Delete", bundle: .macOSBridge))
        alert.addButton(withTitle: String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge))
        let isHidden = PreferencesManager.shared.hiddenHomeKitGroupIds.contains(group.id)
        if group.isHomeKit, !isHidden {
            alert.addButton(withTitle: String(localized: "common.hide", defaultValue: "Hide", bundle: .macOSBridge))
        }

        switch alert.runModal() {
        case .alertFirstButtonReturn: onDelete?(group)
        case .alertThirdButtonReturn: onHide?(group)
        default: return
        }
        close(.OK)
    }

    @objc private func saveTapped() {
        let deviceIds = deviceList.picker.deviceIds
        let icon = DeviceGroup.inferIcon(for: deviceIds, in: menuData)
        let showGroupSwitch = groupSwitch.state == .on
        let showAsSubmenu = submenuSwitch.state == .on

        var group: DeviceGroup
        if let existingGroup {
            group = DeviceGroup(id: existingGroup.id, name: name, icon: icon, deviceIds: deviceIds, roomId: selectedRoomId, showGroupSwitch: showGroupSwitch, showAsSubmenu: showAsSubmenu)
        } else {
            group = DeviceGroup(name: name, icon: icon, deviceIds: deviceIds, roomId: selectedRoomId, showGroupSwitch: showGroupSwitch, showAsSubmenu: showAsSubmenu)
        }
        group.isHomeKit = isHomeKitGroup || createsInHome
        onSave?(group)
        close(.OK)
    }
}
