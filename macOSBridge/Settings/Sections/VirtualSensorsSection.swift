//
//  VirtualSensorsSection.swift
//  macOSBridge
//
//  The virtual sensors on the Sensors pane, published to Apple Home. Each has a
//  state button to flip its reading and watch it move in Apple Home + the
//  events feed, and the add/edit form replaces the list inline. Rooms are
//  assigned in Apple Home after pairing.
//
import AppKit

final class VirtualSensorsSection: SettingsPane, SensorsPart {

    var isActive = SensorsSection.isActive {
        didSet {
            guard isActive != oldValue else { return }
            cancelForm()
            rebuildList()
        }
    }

    private var listViews: [NSView] = []
    private var listCard: SettingsCardView!
    private(set) var addSensorButton: NSButton!

    // Inline add / edit form (replaces the list while open)
    private var formViews: [NSView] = []
    private var formHeader: SettingsSectionHeader!
    private let nameField = NSTextField()
    private let typePopUp = SettingsPopUpButton()
    private let rolePopUp = SettingsPopUpButton()
    private var roleRow: NSView!
    private var criticalRow: SettingsRow!
    private var errorRow: SettingsRow!
    private var editingDeviceId: UUID?

    private let orderedTypes: [VirtualSensorType] =
        [.contact, .motion, .occupancy, .leak, .smoke, .carbonMonoxide, .carbonDioxide]
    private let orderedRoles: [ContactRole] = [.generic, .door, .window]

    private var newTitle: String {
        String(localized: "settings.sensors.virtual_new", defaultValue: "New sensor", bundle: .macOSBridge)
    }

    private var editTitle: String {
        String(localized: "settings.sensors.virtual_edit", defaultValue: "Edit sensor", bundle: .macOSBridge)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
        NotificationCenter.default.addObserver(self, selector: #selector(storeDidChange), name: VirtualDeviceStore.didChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - Layout

    private func setupContent() {
        listCard = SettingsCardView(rows: [])
        addSensorButton = button(String(localized: "settings.sensors.virtual_add", defaultValue: "Add sensor", bundle: .macOSBridge), action: #selector(showAddForm))
        listViews.append(addHeader(String(localized: "settings.sensors.virtual_header", defaultValue: "Virtual sensors", bundle: .macOSBridge)))
        addFullWidth(listCard)
        listViews.append(listCard)
        listViews.append(addButtons([addSensorButton]))

        setupForm()
        setFormVisible(false)
        rebuildList()
    }

    // MARK: - Add / edit form

    private func setupForm() {
        formHeader = addHeader(newTitle)
        formViews.append(formHeader)

        typePopUp.addItems(withTitles: orderedTypes.map(displayName))
        rolePopUp.addItems(withTitles: orderedRoles.map(displayName))
        roleRow = popUpRow(String(localized: "settings.homekit_bridge.form.role_label", defaultValue: "Role", bundle: .macOSBridge), control: rolePopUp)
        criticalRow = noteRow("")
        criticalRow.titleLabel.textColor = .systemOrange
        errorRow = noteRow("")
        errorRow.titleLabel.textColor = .systemRed

        formViews.append(addCard([
            fieldRow(
                String(localized: "settings.homekit_bridge.form.name_label", defaultValue: "Name", bundle: .macOSBridge),
                subtitle: String(localized: "settings.homekit_bridge.form.room_note", defaultValue: "The room is chosen in the Apple Home app after pairing.", bundle: .macOSBridge),
                field: nameField,
                placeholder: String(localized: "settings.homekit_bridge.form.name_placeholder", defaultValue: "Name (e.g. Front Door)", bundle: .macOSBridge)
            ),
            popUpRow(
                String(localized: "settings.homekit_bridge.form.type_label", defaultValue: "Type", bundle: .macOSBridge),
                control: typePopUp,
                action: #selector(typeChanged)
            ),
            roleRow,
            criticalRow,
            errorRow
        ]))

        let cancel = button(String(localized: "settings.homekit_bridge.form.cancel_button", defaultValue: "Cancel", bundle: .macOSBridge), action: #selector(cancelForm))
        cancel.keyEquivalent = "\u{1b}"  // Esc
        let save = button(String(localized: "settings.homekit_bridge.form.save_button", defaultValue: "Save", bundle: .macOSBridge), action: #selector(saveDevice))
        save.keyEquivalent = "\r"
        formViews.append(addButtons([cancel, save]))
    }

    /// Swap the list for the add/edit form (and back).
    private func setFormVisible(_ visible: Bool) {
        listViews.forEach { $0.isHidden = visible }
        formViews.forEach { $0.isHidden = !visible }
    }

    private func showFormError(_ message: String?) {
        errorRow.titleLabel.stringValue = message ?? ""
        errorRow.isHidden = message == nil
    }

    // MARK: - List

    private func rebuildList() {
        addSensorButton.isEnabled = isActive
        listCard.isDimmed = !isActive
        let devices = VirtualDeviceStore.shared.devices
        listCard.setRows(devices.isEmpty
            ? [noteRow(String(localized: "settings.sensors.virtual_empty", defaultValue: "No virtual sensors yet.", bundle: .macOSBridge))]
            : devices.map(createDeviceRow))
    }

    private func createDeviceRow(_ device: VirtualDevice) -> NSView {
        // State toggle BUTTON - clicking flips the reading (not a power switch).
        let stateButton = button(device.type.stateWord(on: device.state), action: #selector(deviceToggled(_:)))
        stateButton.toolTip = String(localized: "settings.homekit_bridge.toggle_state.tooltip", defaultValue: "Toggle state", bundle: .macOSBridge)
        stateButton.identifier = NSUserInterfaceItemIdentifier(device.id.uuidString)
        stateButton.contentTintColor = device.state ? .controlAccentColor : .secondaryLabelColor
        stateButton.translatesAutoresizingMaskIntoConstraints = false
        stateButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 72).isActive = true

        let edit = iconButton("pencil-simple", label: editTitle, action: #selector(editDeviceAction(_:)), id: device.id)
        let remove = iconButton(
            "x-circle",
            label: String(localized: "common.delete", defaultValue: "Delete", bundle: .macOSBridge),
            action: #selector(removeDeviceAction(_:)),
            id: device.id
        )
        [stateButton, edit, remove].forEach { $0.isEnabled = isActive }
        return SettingsRow(title: device.name, subtitle: displayName(device.type), control: SettingsRow.controls([stateButton, edit, remove]))
    }

    @objc private func storeDidChange() {
        DispatchQueue.main.async { [weak self] in self?.rebuildList() }
    }

    private func device(for sender: NSButton) -> VirtualDevice? {
        sender.identifier.flatMap { UUID(uuidString: $0.rawValue) }.flatMap(VirtualDeviceStore.shared.device(id:))
    }

    // MARK: - Actions

    @objc private func showAddForm() {
        editingDeviceId = nil
        formHeader.title = newTitle
        nameField.stringValue = ""
        typePopUp.selectItem(at: 0)
        rolePopUp.selectItem(at: 0)
        openForm()
    }

    @objc private func editDeviceAction(_ sender: NSButton) {
        guard let device = device(for: sender) else { return }
        editingDeviceId = device.id
        formHeader.title = editTitle
        nameField.stringValue = device.name
        typePopUp.selectItem(at: orderedTypes.firstIndex(of: device.type) ?? 0)
        rolePopUp.selectItem(at: device.role.flatMap(orderedRoles.firstIndex(of:)) ?? 0)
        openForm()
    }

    private func openForm() {
        showFormError(nil)
        typeChanged()
        setFormVisible(true)
        window?.makeFirstResponder(nameField)
    }

    @objc private func cancelForm() {
        editingDeviceId = nil
        setFormVisible(false)
    }

    /// Role only applies to contact; the safety sensors carry a critical-alert note.
    @objc private func typeChanged() {
        let type = orderedTypes[typePopUp.indexOfSelectedItem]
        roleRow.isHidden = (type != .contact)
        criticalRow.isHidden = !type.isCriticalAlertType
        criticalRow.titleLabel.stringValue = type.isCriticalAlertType
            ? String(localized: "settings.homekit_bridge.form.critical_note", defaultValue: "Apple Home can raise critical alerts for \(displayName(type)) sensors.", bundle: .macOSBridge)
            : ""
    }

    @objc private func saveDevice() {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { showFormError(String(localized: "settings.homekit_bridge.form.error.name_required", defaultValue: "Name is required.", bundle: .macOSBridge)); return }
        let type = orderedTypes[typePopUp.indexOfSelectedItem]
        let role = orderedRoles[rolePopUp.indexOfSelectedItem]

        if let editId = editingDeviceId, var device = VirtualDeviceStore.shared.device(id: editId) {
            let clash = VirtualDeviceStore.shared.devices.contains {
                $0.id != editId && $0.name.lowercased() == name.lowercased()
            }
            if clash { showFormError(String(localized: "error.virtual_device.duplicate_name", defaultValue: "A device named \"\(name)\" already exists.", bundle: .macOSBridge)); return }
            device.name = name
            device.type = type
            device.role = type == .contact ? role : nil
            VirtualDeviceStore.shared.update(device)
            editingDeviceId = nil
            Task { await VirtualBridgeService.shared.updateDevice(device) }
        } else {
            do {
                let device = try VirtualDeviceStore.shared.add(name: name, type: type, role: role, room: nil)
                Task { await VirtualBridgeService.shared.addDevice(device) }
            } catch {
                showFormError(error.localizedDescription)
                return
            }
        }
        setFormVisible(false)
        rebuildList()
    }

    @objc private func removeDeviceAction(_ sender: NSButton) {
        guard let device = device(for: sender) else { return }

        let usedBy = AutomationStore.shared.automations.filter { automation in
            automation.actions.contains { if case .setVirtualSensor(let a) = $0 { return a.deviceId == device.id }; return false }
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "settings.homekit_bridge.delete_alert.title", defaultValue: "Delete \"\(device.name)\"?", bundle: .macOSBridge)
        if usedBy.isEmpty {
            alert.informativeText = String(localized: "settings.homekit_bridge.delete_alert.message", defaultValue: "This virtual sensor will be removed from Apple Home.", bundle: .macOSBridge)
        } else {
            let names = usedBy.map { "\u{2022} \($0.name)" }.joined(separator: "\n")
            let plural = usedBy.count == 1
            alert.informativeText = String(localized: "settings.homekit_bridge.delete_alert.used_by", defaultValue: "This sensor is used by \(usedBy.count) automation\(plural ? "" : "s"):\n\(names)\n\nDeleting it will break \(plural ? "that automation" : "those automations").", bundle: .macOSBridge)
        }
        alert.addButton(withTitle: String(localized: "common.delete", defaultValue: "Delete", bundle: .macOSBridge))
        alert.addButton(withTitle: String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        VirtualDeviceStore.shared.remove(id: device.id)
        Task { await VirtualBridgeService.shared.removeDevice(aid: device.aid) }
        AutomationEngine.shared.reload()   // drop/stop any automation that depended on it
        rebuildList()
    }

    @objc private func deviceToggled(_ sender: NSButton) {
        guard let device = device(for: sender) else { return }
        let newState = !device.state
        VirtualControl.setState(device, on: newState)
        sender.title = device.type.stateWord(on: newState)
        sender.contentTintColor = newState ? .controlAccentColor : .secondaryLabelColor
    }

    // MARK: - Helpers

    // Type names live on VirtualSensorType.displayName so the bridge and the
    // automations trigger picker share one localized source.
    private func displayName(_ type: VirtualSensorType) -> String { type.displayName }

    private func displayName(_ role: ContactRole) -> String {
        switch role {
        case .generic: return String(localized: "settings.homekit_bridge.role.generic", defaultValue: "Generic", bundle: .macOSBridge)
        case .door: return String(localized: "settings.homekit_bridge.role.door", defaultValue: "Door", bundle: .macOSBridge)
        case .window: return String(localized: "settings.homekit_bridge.role.window", defaultValue: "Window", bundle: .macOSBridge)
        }
    }
}
