//
//  HomeKitBridgeSection.swift
//  macOSBridge
//
//  Settings pane for the virtual HomeKit bridge: a master enable toggle, the
//  pairing setup code + status + reset, and the managed list of virtual devices.
//  Each device has a state toggle button to flip its reading and watch it move
//  in Apple Home + the events feed. Pairing instructions live behind an info
//  popover (one-time content), and the add/edit form replaces the list inline.
//  Rooms are assigned in Apple Home after pairing.
//
import AppKit

class HomeKitBridgeSection: SettingsPane, HomeDataPane {

    private let enableSwitch = NSSwitch()
    private let statusLabel = SettingsRow.valueLabel()
    private let codeLabel = SettingsRow.valueLabel(monospaced: true)

    private var devicesHeader: NSView!
    private var devicesCard: SettingsCardView!
    private var devicesButtons: NSView!

    // Inline add / edit form (replaces the device list while open)
    private var formHeader: SettingsSectionHeader!
    private var formCard: NSView!
    private var formButtons: NSView!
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

    /// Embedded below the bridge content - automations belong to the bridge.
    private let automationsSection = AutomationsSection()

    /// Rebuilt on each show so the QR code always reflects the current setup code.
    private var instructionsPopover: NSPopover?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
        observeNotifications()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - Layout

    private func setupContent() {
        addProBannerIfNeeded()

        enableSwitch.isEnabled = ProStatusCache.shared.isPro
        enableSwitch.state = PreferencesManager.shared.virtualBridgeEnabled ? .on : .off
        addCard([
            mainSwitchRow(
                for: .homeKitBridge,
                title: String(localized: "settings.homekit_bridge.enable_toggle", defaultValue: "Enable HomeKit bridge", bundle: .macOSBridge),
                subtitle: String(localized: "settings.homekit_bridge.description", defaultValue: "Publish virtual sensors to Apple Home over HomeKit. Rooms are assigned in Apple Home after pairing.", bundle: .macOSBridge),
                control: enableSwitch,
                action: #selector(enableSwitchChanged)
            )
        ])
        addCard([
            SettingsRow(
                title: String(localized: "settings.homekit_bridge.status_label", defaultValue: "Status", bundle: .macOSBridge),
                control: statusLabel
            ),
            createSetupCodeRow()
        ])

        devicesHeader = addHeader(String(localized: "settings.homekit_bridge.devices_header", defaultValue: "Virtual devices", bundle: .macOSBridge))
        devicesCard = addCard([])
        devicesButtons = addButtons([
            button(String(localized: "settings.homekit_bridge.add_device_button", defaultValue: "Add device", bundle: .macOSBridge), action: #selector(showAddForm))
        ])
        setupForm()
        setFormVisible(false)

        // Automations drive the virtual sensors published by this bridge, so
        // they live at the bottom of the same pane rather than in their own tab.
        addFullWidth(automationsSection)

        rebuildDevicesList()
        updateStatusDisplay()
    }

    /// Forward live accessory data to the embedded automations section (its
    /// trigger picker lists HomeKit sensors).
    func configure(with data: MenuData) {
        automationsSection.configure(with: data)
    }

    /// Setup code, an info affordance for the (one-time) pairing steps, and reset.
    private func createSetupCodeRow() -> SettingsRow {
        codeLabel.stringValue = PreferencesManager.shared.virtualBridgeSetupCode
        codeLabel.isSelectable = true

        let infoButton = NSButton(title: "", target: self, action: #selector(showInstructions(_:)))
        infoButton.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: String(localized: "settings.homekit_bridge.info.accessibility", defaultValue: "How to pair", bundle: .macOSBridge))
        infoButton.imagePosition = .imageOnly
        infoButton.isBordered = false
        infoButton.contentTintColor = .secondaryLabelColor
        infoButton.toolTip = String(localized: "settings.homekit_bridge.info.tooltip", defaultValue: "How to add this bridge to Apple Home", bundle: .macOSBridge)

        let resetButton = button(String(localized: "settings.homekit_bridge.reset_pairing_button", defaultValue: "Reset pairing", bundle: .macOSBridge), action: #selector(resetPairingAction))

        return SettingsRow(
            title: String(localized: "settings.homekit_bridge.setup_code_label", defaultValue: "Setup code", bundle: .macOSBridge),
            control: SettingsRow.controls([codeLabel, infoButton, resetButton])
        )
    }

    // MARK: - Add / edit form

    private func setupForm() {
        formHeader = addHeader(String(localized: "settings.homekit_bridge.form.new_title", defaultValue: "New device", bundle: .macOSBridge))

        typePopUp.addItems(withTitles: orderedTypes.map(displayName))
        rolePopUp.addItems(withTitles: orderedRoles.map(displayName))
        roleRow = popUpRow(String(localized: "settings.homekit_bridge.form.role_label", defaultValue: "Role", bundle: .macOSBridge), control: rolePopUp)
        criticalRow = noteRow("")
        criticalRow.titleLabel.textColor = .systemOrange
        errorRow = noteRow("")
        errorRow.titleLabel.textColor = .systemRed

        formCard = addCard([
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
        ])

        let cancel = button(String(localized: "settings.homekit_bridge.form.cancel_button", defaultValue: "Cancel", bundle: .macOSBridge), action: #selector(cancelAdd))
        cancel.keyEquivalent = "\u{1b}"  // Esc
        let save = button(String(localized: "settings.homekit_bridge.form.save_button", defaultValue: "Save", bundle: .macOSBridge), action: #selector(saveDevice))
        save.keyEquivalent = "\r"
        formButtons = addButtons([cancel, save])
    }

    /// Swap the device list for the add/edit form (and back).
    private func setFormVisible(_ visible: Bool) {
        for view in [devicesHeader, devicesCard, devicesButtons] as [NSView] {
            view.isHidden = visible
        }
        for view in [formHeader, formCard, formButtons] as [NSView] {
            view.isHidden = !visible
        }
    }

    private func showFormError(_ message: String?) {
        errorRow.titleLabel.stringValue = message ?? ""
        errorRow.isHidden = message == nil
    }

    // MARK: - Device list

    private func rebuildDevicesList() {
        let devices = VirtualDeviceStore.shared.devices
        devicesCard.setRows(devices.isEmpty
            ? [noteRow(String(localized: "settings.homekit_bridge.devices_empty", defaultValue: "No virtual devices yet.", bundle: .macOSBridge))]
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

        let edit = iconButton(
            "pencil-simple",
            label: String(localized: "settings.homekit_bridge.form.edit_title", defaultValue: "Edit device", bundle: .macOSBridge),
            action: #selector(editDeviceAction(_:)),
            id: device.id
        )
        let remove = iconButton(
            "x-circle",
            label: String(localized: "common.delete", defaultValue: "Delete", bundle: .macOSBridge),
            action: #selector(removeDeviceAction(_:)),
            id: device.id
        )
        return SettingsRow(title: device.name, subtitle: displayName(device.type), control: SettingsRow.controls([stateButton, edit, remove]))
    }

    // MARK: - Actions

    @objc private func enableSwitchChanged(_ sender: NSSwitch) {
        let enabled = sender.state == .on
        PreferencesManager.shared.virtualBridgeEnabled = enabled
        if enabled {
            VirtualBridgeService.shared.startIfEnabled()
        } else {
            Task { await VirtualBridgeService.shared.stop() }
        }
        // start() is a silent no-op with zero devices (no status notification
        // fires), so refresh here to surface the "waiting for devices" hint.
        updateStatusDisplay()
    }

    @objc private func showInstructions(_ sender: NSButton) {
        let popover = makeInstructionsPopover()
        instructionsPopover = popover
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
    }

    @objc private func showAddForm() {
        editingDeviceId = nil
        formHeader.title = String(localized: "settings.homekit_bridge.form.new_title", defaultValue: "New device", bundle: .macOSBridge)
        nameField.stringValue = ""
        typePopUp.selectItem(at: 0)
        rolePopUp.selectItem(at: 0)
        showFormError(nil)
        typeChanged()
        setFormVisible(true)
        window?.makeFirstResponder(nameField)
    }

    private func showEditForm(_ device: VirtualDevice) {
        editingDeviceId = device.id
        formHeader.title = String(localized: "settings.homekit_bridge.form.edit_title", defaultValue: "Edit device", bundle: .macOSBridge)
        nameField.stringValue = device.name
        if let idx = orderedTypes.firstIndex(of: device.type) { typePopUp.selectItem(at: idx) }
        if let role = device.role, let idx = orderedRoles.firstIndex(of: role) {
            rolePopUp.selectItem(at: idx)
        } else {
            rolePopUp.selectItem(at: 0)
        }
        showFormError(nil)
        typeChanged()
        setFormVisible(true)
        window?.makeFirstResponder(nameField)
    }

    @objc private func cancelAdd() {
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
            setFormVisible(false)
            rebuildDevicesList()
        } else {
            do {
                let device = try VirtualDeviceStore.shared.add(
                    name: name, type: type, role: role, room: nil)
                Task { await VirtualBridgeService.shared.addDevice(device) }
                setFormVisible(false)
                rebuildDevicesList()
            } catch {
                showFormError(error.localizedDescription)
            }
        }
    }

    @objc private func removeDeviceAction(_ sender: NSButton) {
        guard let idString = sender.identifier?.rawValue,
              let id = UUID(uuidString: idString),
              let device = VirtualDeviceStore.shared.device(id: id) else { return }

        let usedBy = AutomationStore.shared.automations.filter { automation in
            automation.actions.contains { if case .setVirtualSensor(let a) = $0 { return a.deviceId == id }; return false }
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

        let aid = device.aid
        VirtualDeviceStore.shared.remove(id: id)
        Task { await VirtualBridgeService.shared.removeDevice(aid: aid) }
        AutomationEngine.shared.reload()   // drop/stop any automation that depended on it
        rebuildDevicesList()
    }

    @objc private func editDeviceAction(_ sender: NSButton) {
        guard let idString = sender.identifier?.rawValue,
              let id = UUID(uuidString: idString),
              let device = VirtualDeviceStore.shared.device(id: id) else { return }
        showEditForm(device)
    }

    @objc private func deviceToggled(_ sender: NSButton) {
        guard let idString = sender.identifier?.rawValue,
              let id = UUID(uuidString: idString),
              let device = VirtualDeviceStore.shared.device(id: id) else { return }
        let newState = !device.state
        VirtualControl.setState(device, on: newState)
        sender.title = device.type.stateWord(on: newState)
        sender.contentTintColor = newState ? .controlAccentColor : .secondaryLabelColor
    }

    @objc private func resetPairingAction() {
        let alert = NSAlert()
        alert.messageText = String(localized: "settings.homekit_bridge.reset_alert.title", defaultValue: "Reset HomeKit pairing?", bundle: .macOSBridge)
        alert.informativeText = String(localized: "settings.homekit_bridge.reset_alert.message", defaultValue: "This unpairs the bridge and generates a new setup code. Remove \"Itsyhome Bridge\" from the Apple Home app, then add it again with the new code.", bundle: .macOSBridge)
        alert.addButton(withTitle: String(localized: "settings.homekit_bridge.reset_alert.confirm_button", defaultValue: "Reset", bundle: .macOSBridge))
        alert.addButton(withTitle: String(localized: "settings.homekit_bridge.reset_alert.cancel_button", defaultValue: "Cancel", bundle: .macOSBridge))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            await VirtualBridgeService.shared.resetPairing()
            await MainActor.run {
                self.codeLabel.stringValue = PreferencesManager.shared.virtualBridgeSetupCode
                self.updateStatusDisplay()
            }
        }
    }

    // MARK: - Status

    private func observeNotifications() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(statusDidChange),
            name: VirtualBridgeService.statusChangedNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(storeDidChange),
            name: VirtualDeviceStore.didChangeNotification, object: nil)
    }

    @objc private func statusDidChange() {
        DispatchQueue.main.async { [weak self] in self?.updateStatusDisplay() }
    }

    @objc private func storeDidChange() {
        DispatchQueue.main.async { [weak self] in
            self?.rebuildDevicesList()
            self?.updateStatusDisplay()   // adding/removing the last device flips the waiting hint
        }
    }

    private func updateStatusDisplay() {
        switch VirtualBridgeService.shared.status {
        case .stopped:
            // The bridge deliberately doesn't start with zero devices, and the
            // start call is a silent no-op - explain what's missing instead of
            // showing a bare "Stopped".
            if PreferencesManager.shared.virtualBridgeEnabled, VirtualDeviceStore.shared.devices.isEmpty {
                statusLabel.stringValue = String(localized: "settings.homekit_bridge.status.waiting_for_devices", defaultValue: "Waiting – add a virtual device to start", bundle: .macOSBridge)
                statusLabel.textColor = .systemOrange
            } else {
                statusLabel.stringValue = String(localized: "settings.homekit_bridge.status.stopped", defaultValue: "Stopped", bundle: .macOSBridge)
                statusLabel.textColor = .secondaryLabelColor
            }
        case .running:
            statusLabel.stringValue = String(localized: "settings.homekit_bridge.status.running", defaultValue: "Running", bundle: .macOSBridge)
            statusLabel.textColor = .systemGreen
        case .error(let message):
            statusLabel.stringValue = String(localized: "settings.homekit_bridge.status.error", defaultValue: "Error: \(message)", bundle: .macOSBridge)
            statusLabel.textColor = .systemRed
        }
    }

    // MARK: - Instructions popover

    private func makeInstructionsPopover() -> NSPopover {
        let pop = NSPopover()
        pop.behavior = .transient

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 8
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false

        stack.addArrangedSubview(createLabel(String(localized: "settings.homekit_bridge.instructions.title", defaultValue: "Add to Apple Home", bundle: .macOSBridge), style: .sectionHeader))

        if let uri = HAPSetupQRCode.setupURI(setupCode: PreferencesManager.shared.virtualBridgeSetupCode,
                                             setupID: VirtualBridgeService.setupID),
           let qr = HAPSetupQRCode.qrImage(uri: uri, size: 140) {
            let imageView = NSImageView(image: qr)
            imageView.translatesAutoresizingMaskIntoConstraints = false
            let wrap = NSView()
            wrap.translatesAutoresizingMaskIntoConstraints = false
            wrap.addSubview(imageView)
            NSLayoutConstraint.activate([
                imageView.widthAnchor.constraint(equalToConstant: 140),
                imageView.heightAnchor.constraint(equalToConstant: 140),
                imageView.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 4),
                imageView.bottomAnchor.constraint(equalTo: wrap.bottomAnchor, constant: -4),
                imageView.centerXAnchor.constraint(equalTo: wrap.centerXAnchor)
            ])
            stack.addArrangedSubview(wrap)
            wrap.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

            let scanHint = createLabel(String(localized: "settings.homekit_bridge.instructions.scan_hint", defaultValue: "Scan with the iPhone camera or the Home app, or add manually:", bundle: .macOSBridge), style: .caption)
            scanHint.lineBreakMode = .byWordWrapping
            scanHint.maximumNumberOfLines = 0
            scanHint.preferredMaxLayoutWidth = 280
            stack.addArrangedSubview(scanHint)
        }

        let steps = [
            String(localized: "settings.homekit_bridge.instructions.step1", defaultValue: "1. Add a device and enable the bridge.", bundle: .macOSBridge),
            String(localized: "settings.homekit_bridge.instructions.step2", defaultValue: "2. In the Home app: Add Accessory, then More options.", bundle: .macOSBridge),
            String(localized: "settings.homekit_bridge.instructions.step3", defaultValue: "3. Pick \u{201C}Itsyhome Bridge\u{201D} and enter the setup code.", bundle: .macOSBridge),
            String(localized: "settings.homekit_bridge.instructions.step4", defaultValue: "4. Assign each device to a room in the Home app.", bundle: .macOSBridge)
        ]
        for step in steps {
            let l = createLabel(step, style: .body)
            l.lineBreakMode = .byWordWrapping
            l.maximumNumberOfLines = 0
            l.preferredMaxLayoutWidth = 280
            stack.addArrangedSubview(l)
        }

        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16)
        ])
        let vc = NSViewController()
        vc.view = container
        pop.contentViewController = vc
        container.widthAnchor.constraint(equalToConstant: 320).isActive = true
        pop.contentSize = NSSize(width: 320, height: container.fittingSize.height)
        return pop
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
