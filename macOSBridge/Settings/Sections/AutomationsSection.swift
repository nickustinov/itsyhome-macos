//
//  AutomationsSection.swift
//  macOSBridge
//
//  Automations section, embedded at the bottom of the Sensors settings pane
//  (the automations drive virtual sensors, so they live together): a list
//  of automations each showing a live status (idle / waiting / active), with an
//  inline WHEN / FOR / THEN builder that replaces the list. v1 builds "WHEN
//  <accessory> reaches a state FOR <duration> THEN set a virtual sensor
//  (re-pulsing it)". The engine runs whenever Pro is active; each automation
//  has its own enabled toggle (no master switch).
//
import AppKit

class AutomationsSection: SettingsPane, HomeDataPane, SensorsPart {

    var isActive = SensorsSection.isActive {
        didSet {
            guard isActive != oldValue else { return }
            cancelForm()
            rebuildAutomationsList()
        }
    }

    private var addAutomationButton: NSButton!
    private var automationsCard: SettingsCardView!
    private var listViews: [NSView] = []

    // Inline builder
    private var formViews: [NSView] = []
    private var formHeader: SettingsSectionHeader!
    private let nameField = NSTextField()
    private let triggerPopUp = SettingsPopUpButton()
    private let statePopUp = SettingsPopUpButton()
    private let durationField = NSTextField()
    private let durationUnitPopUp = SettingsPopUpButton()
    private let devicePopUp = SettingsPopUpButton()
    private var deviceRow: SettingsRow!
    private let rePulseSwitch = NSSwitch()
    private let rePulseField = NSTextField()
    private let rePulseUnitPopUp = SettingsPopUpButton()
    private var errorCard: NSView!
    private var errorRow: SettingsRow!
    private var editingAutomationId: UUID?

    private var menuData: MenuData?
    private var triggerOptions: [TriggerOption] = []
    private var deviceOptions: [VirtualDevice] = []

    private var automationStatusLabels: [UUID: NSTextField] = [:]
    private var statusTimer: Timer?

    private struct TriggerOption {
        let accessoryName: String
        let characteristicId: UUID
        let label: String        // sensor type display, e.g. "Contact"
        let title: String        // "Front Door - Contact"
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
        observeNotifications()
        statusTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.updateStatuses()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { NotificationCenter.default.removeObserver(self); statusTimer?.invalidate() }

    func configure(with data: MenuData) {
        menuData = data
        rebuildTriggerOptions()
        rebuildAutomationsList()
    }

    // MARK: - Layout

    // No Pro banner here: this section is embedded in SensorsSection,
    // which already shows one.
    private func setupContent() {
        listViews.append(addHeader(
            String(localized: "settings.automations.title", defaultValue: "Automations", bundle: .macOSBridge),
            note: String(localized: "settings.automations.description", defaultValue: "Automations watch a HomeKit accessory and, when it holds a state for a duration, set a virtual sensor (re-pulsing it) - so Apple Home can automate on conditions HomeKit can't compute itself, like \"open for 15 minutes\".", bundle: .macOSBridge)
        ))
        automationsCard = addCard([])
        listViews.append(automationsCard)
        addAutomationButton = button(String(localized: "settings.automations.add_button", defaultValue: "Add automation", bundle: .macOSBridge), action: #selector(showAddForm))
        listViews.append(addButtons([addAutomationButton]))

        setupForm()
        setFormVisible(false)
        rebuildAutomationsList()
    }

    // MARK: - Builder form

    private func setupForm() {
        formHeader = addHeader(String(localized: "settings.automations.form.new_title", defaultValue: "New automation", bundle: .macOSBridge))
        formViews.append(formHeader)
        formViews.append(addCard([
            fieldRow(
                String(localized: "settings.automations.form.name_label", defaultValue: "Name", bundle: .macOSBridge),
                field: nameField,
                placeholder: String(localized: "settings.automations.form.name_placeholder", defaultValue: "Name (e.g. Front Door left open)", bundle: .macOSBridge)
            )
        ]))

        // WHEN
        formViews.append(addHeader(String(localized: "settings.automations.form.when_label", defaultValue: "WHEN", bundle: .macOSBridge)))
        formViews.append(addCard([
            popUpRow(
                String(localized: "settings.automations.form.accessory_label", defaultValue: "Accessory", bundle: .macOSBridge),
                control: triggerPopUp,
                action: #selector(triggerChanged)
            ),
            popUpRow(String(localized: "settings.automations.form.is_label", defaultValue: "Is", bundle: .macOSBridge), control: statePopUp)
        ]))

        // FOR
        durationField.placeholderString = "0"
        setupDuration(field: durationField, unit: durationUnitPopUp)
        formViews.append(addHeader(String(localized: "settings.automations.form.for_label", defaultValue: "FOR", bundle: .macOSBridge)))
        formViews.append(addCard([
            SettingsRow(
                title: String(localized: "settings.automations.form.duration_label", defaultValue: "Duration", bundle: .macOSBridge),
                subtitle: String(localized: "settings.automations.form.duration_note", defaultValue: "0 = fire immediately. Time-of-day and presence conditions stay in Apple Home.", bundle: .macOSBridge),
                control: SettingsRow.controls([durationField, durationUnitPopUp])
            )
        ]))

        // THEN, with the re-pulse interval
        deviceRow = popUpRow(
            String(localized: "settings.automations.form.sensor_label", defaultValue: "Sensor", bundle: .macOSBridge),
            subtitle: "",
            control: devicePopUp,
            action: #selector(deviceChanged)
        )
        rePulseSwitch.controlSize = .mini
        setupDuration(field: rePulseField, unit: rePulseUnitPopUp)
        formViews.append(addHeader(String(localized: "settings.automations.form.then_label", defaultValue: "THEN set a virtual sensor", bundle: .macOSBridge)))
        formViews.append(addCard([
            deviceRow,
            SettingsRow(
                title: String(localized: "settings.automations.form.repulse_label", defaultValue: "Re-pulse", bundle: .macOSBridge),
                subtitle: String(localized: "settings.automations.form.repulse_note", defaultValue: "Apple Home automations fire on a change, not a held state. Re-pulse re-fires the sensor on this interval while it's active, so a time- or presence-gated automation can still catch it.", bundle: .macOSBridge),
                control: rePulseSwitch
            ),
            SettingsRow(
                title: String(localized: "settings.automations.form.repulse_every", defaultValue: "every", bundle: .macOSBridge),
                control: SettingsRow.controls([rePulseField, rePulseUnitPopUp])
            )
        ]))

        errorRow = noteRow("")
        errorRow.titleLabel.textColor = .systemRed
        errorCard = addCard([errorRow])

        let cancel = button(String(localized: "settings.automations.form.cancel_button", defaultValue: "Cancel", bundle: .macOSBridge), action: #selector(cancelForm))
        cancel.keyEquivalent = "\u{1b}"
        let save = button(String(localized: "settings.automations.form.save_button", defaultValue: "Save", bundle: .macOSBridge), action: #selector(saveAutomation))
        save.keyEquivalent = "\r"
        formViews.append(addButtons([cancel, save]))
    }

    /// A number with its unit; minutes are the usual choice.
    private func setupDuration(field: NSTextField, unit: SettingsPopUpButton) {
        field.alignment = .right
        field.bezelStyle = .roundedBezel
        field.widthAnchor.constraint(equalToConstant: 60).isActive = true
        unit.addItems(withTitles: [
            String(localized: "settings.automations.unit.seconds", defaultValue: "Seconds", bundle: .macOSBridge),
            String(localized: "settings.automations.unit.minutes", defaultValue: "Minutes", bundle: .macOSBridge)
        ])
        unit.selectItem(at: 1)
    }

    private func setFormVisible(_ visible: Bool) {
        listViews.forEach { $0.isHidden = visible }
        formViews.forEach { $0.isHidden = !visible }
        showFormError(nil)
    }

    private func showFormError(_ message: String?) {
        errorRow.titleLabel.stringValue = message ?? ""
        errorCard.isHidden = message == nil
    }

    // MARK: - Options

    private func rebuildTriggerOptions() {
        var opts: [TriggerOption] = []
        for acc in menuData?.accessories ?? [] {
            for svc in acc.services {
                let pairs: [(String?, String)] = [
                    (svc.contactSensorStateId, "Contact"),
                    (svc.motionDetectedId, "Motion"),
                    (svc.occupancyDetectedId, "Occupancy"),
                    (svc.leakDetectedId, "Leak"),
                    (svc.smokeDetectedId, "Smoke"),
                    (svc.carbonMonoxideDetectedId, "Carbon Monoxide"),
                    (svc.carbonDioxideDetectedId, "Carbon Dioxide")
                ]
                for (idStr, label) in pairs {
                    if let idStr, let id = UUID(uuidString: idStr) {
                        // `label` stays English (stored key); the shown title uses
                        // the localized type name.
                        let typeName = Self.sensorType(forTriggerLabel: label)?.displayName ?? label
                        opts.append(TriggerOption(accessoryName: acc.name, characteristicId: id,
                            label: label, title: "\(acc.name) - \(typeName)"))
                    }
                }
            }
        }
        triggerOptions = opts
        triggerPopUp.removeAllItems()
        triggerPopUp.addItems(withTitles: opts.isEmpty ? [String(localized: "settings.automations.trigger.no_sensors", defaultValue: "No sensors found", bundle: .macOSBridge)] : opts.map(\.title))
        triggerChanged()
    }

    private func rebuildDeviceOptions() {
        deviceOptions = VirtualDeviceStore.shared.devices
        devicePopUp.removeAllItems()
        devicePopUp.addItems(withTitles: deviceOptions.isEmpty ? [String(localized: "settings.automations.device.no_sensors", defaultValue: "No virtual sensors", bundle: .macOSBridge)] : deviceOptions.map(\.name))
        deviceChanged()
    }

    /// Maps a trigger option's stable English label to its sensor type. The
    /// label is also stored as `Automation.characteristicLabel`, so it stays
    /// English (a stable key); all display strings come from the type.
    private static func sensorType(forTriggerLabel label: String) -> VirtualSensorType? {
        switch label {
        case "Contact": return .contact
        case "Motion": return .motion
        case "Occupancy": return .occupancy
        case "Leak": return .leak
        case "Smoke": return .smoke
        case "Carbon Monoxide": return .carbonMonoxide
        case "Carbon Dioxide": return .carbonDioxide
        default: return nil
        }
    }

    private func words(forLabel label: String) -> (on: String, off: String) {
        guard let type = Self.sensorType(forTriggerLabel: label) else {
            return (String(localized: "sensor.state.generic.on", defaultValue: "On", bundle: .macOSBridge),
                    String(localized: "sensor.state.generic.off", defaultValue: "Off", bundle: .macOSBridge))
        }
        return (type.stateWord(on: true), type.stateWord(on: false))
    }

    @objc private func triggerChanged() {
        let idx = triggerPopUp.indexOfSelectedItem
        guard idx >= 0, idx < triggerOptions.count else { statePopUp.removeAllItems(); return }
        let w = words(forLabel: triggerOptions[idx].label)
        statePopUp.removeAllItems()
        statePopUp.addItems(withTitles: [w.on, w.off])  // index 0 = active (value 1)
    }

    @objc private func deviceChanged() {
        let idx = devicePopUp.indexOfSelectedItem
        guard idx >= 0, idx < deviceOptions.count else { deviceRow.subtitleLabel?.stringValue = ""; return }
        let d = deviceOptions[idx]
        deviceRow.subtitleLabel?.stringValue = String(localized: "settings.automations.form.action_note", defaultValue: "Sets \(d.name) to \(d.type.stateWord(on: true)) while the trigger holds, then back to \(d.type.stateWord(on: false)) when it clears.", bundle: .macOSBridge)
    }

    // MARK: - Automations list

    private func rebuildAutomationsList() {
        addAutomationButton.isEnabled = isActive
        automationsCard.isDimmed = !isActive
        automationStatusLabels.removeAll()
        let automations = AutomationStore.shared.automations
        automationsCard.setRows(automations.isEmpty
            ? [noteRow(String(localized: "settings.automations.empty", defaultValue: "No automations yet.", bundle: .macOSBridge))]
            : automations.map(createAutomationRow))
        updateStatuses()
    }

    private func createAutomationRow(_ automation: Automation) -> NSView {
        let status = createLabel("", style: .caption)
        automationStatusLabels[automation.id] = status

        let toggle = NSSwitch()
        toggle.controlSize = .mini
        toggle.state = automation.enabled ? .on : .off
        toggle.target = self
        toggle.action = #selector(automationEnabledChanged(_:))
        toggle.identifier = NSUserInterfaceItemIdentifier(automation.id.uuidString)

        let edit = iconButton(
            "pencil-simple",
            label: String(localized: "settings.automations.form.edit_title", defaultValue: "Edit automation", bundle: .macOSBridge),
            action: #selector(editAutomation(_:)),
            id: automation.id
        )
        let remove = iconButton(
            "x-circle",
            label: String(localized: "common.delete", defaultValue: "Delete", bundle: .macOSBridge),
            action: #selector(removeAutomation(_:)),
            id: automation.id
        )
        for control in [toggle, edit, remove] as [NSControl] {
            control.isEnabled = isActive
        }

        let row = SettingsRow(
            title: automation.name,
            subtitle: automationSummary(automation),
            control: SettingsRow.controls([status, toggle, edit, remove])
        )
        if automationTargetMissing(automation) {
            row.subtitleLabel?.textColor = .systemRed
        }
        return row
    }

    private func automationSummary(_ automation: Automation) -> String {
        guard case .accessoryState(let t) = automation.trigger,
              case .setVirtualSensor(let a)? = automation.actions.first else { return automation.name }
        let w = words(forLabel: t.characteristicLabel)
        let stateWord = t.value != 0 ? w.on : w.off
        let dur: String
        if let s = automation.durationSeconds, s > 0 {
            dur = s % 60 == 0
                ? String(localized: "settings.automations.summary.duration_minutes", defaultValue: " for \(s / 60)m", bundle: .macOSBridge)
                : String(localized: "settings.automations.summary.duration_seconds", defaultValue: " for \(s)s", bundle: .macOSBridge)
        } else { dur = "" }
        let target = VirtualDeviceStore.shared.device(id: a.deviceId)?.name
            ?? String(localized: "settings.automations.summary.missing_sensor", defaultValue: "(missing sensor)", bundle: .macOSBridge)
        return String(localized: "settings.automations.summary.format", defaultValue: "\(t.accessoryName) \(stateWord)\(dur) -> \(target)", bundle: .macOSBridge)
    }

    // MARK: - Live status

    private func updateStatuses() {
        for (id, label) in automationStatusLabels {
            let (text, color) = statusText(id)
            label.stringValue = text
            label.textColor = color
        }
    }

    private func statusText(_ id: UUID) -> (String, NSColor) {
        guard let automation = AutomationStore.shared.automation(id: id) else { return ("", .secondaryLabelColor) }
        if automationTargetMissing(automation) { return (String(localized: "settings.automations.status.sensor_deleted", defaultValue: "Sensor deleted", bundle: .macOSBridge), .systemRed) }
        if !automation.enabled { return (String(localized: "settings.automations.status.disabled", defaultValue: "Disabled", bundle: .macOSBridge), .tertiaryLabelColor) }
        switch AutomationEngine.shared.runtimeState(automationId: id) {
        case .active:
            return (String(localized: "settings.automations.status.active", defaultValue: "Active", bundle: .macOSBridge), .systemGreen)
        case .armed:
            if let r = AutomationEngine.shared.armedRemaining(automationId: id) { return (String(localized: "settings.automations.status.waiting_countdown", defaultValue: "Waiting \(r)s", bundle: .macOSBridge), .systemOrange) }
            return (String(localized: "settings.automations.status.waiting", defaultValue: "Waiting", bundle: .macOSBridge), .systemOrange)
        case .idle:
            return (String(localized: "settings.automations.status.idle", defaultValue: "Idle", bundle: .macOSBridge), .secondaryLabelColor)
        }
    }

    /// True if the automation's target virtual sensor no longer exists.
    private func automationTargetMissing(_ automation: Automation) -> Bool {
        guard case .setVirtualSensor(let a)? = automation.actions.first else { return false }
        return VirtualDeviceStore.shared.device(id: a.deviceId) == nil
    }

    // MARK: - Actions

    @objc private func showAddForm() {
        editingAutomationId = nil
        formHeader.title = String(localized: "settings.automations.form.new_title", defaultValue: "New automation", bundle: .macOSBridge)
        nameField.stringValue = ""
        rebuildTriggerOptions()
        rebuildDeviceOptions()
        durationField.stringValue = ""
        durationUnitPopUp.selectItem(at: 1)
        rePulseSwitch.state = .on
        rePulseField.stringValue = "5"
        rePulseUnitPopUp.selectItem(at: 1)
        setFormVisible(true)
    }

    private func showEditForm(_ automation: Automation) {
        editingAutomationId = automation.id
        formHeader.title = String(localized: "settings.automations.form.edit_title", defaultValue: "Edit automation", bundle: .macOSBridge)
        nameField.stringValue = automation.name
        rebuildTriggerOptions()
        rebuildDeviceOptions()
        if case .accessoryState(let t) = automation.trigger,
           let idx = triggerOptions.firstIndex(where: { $0.characteristicId == t.characteristicId }) {
            triggerPopUp.selectItem(at: idx)
            triggerChanged()
            statePopUp.selectItem(at: t.value != 0 ? 0 : 1)
        }
        if let s = automation.durationSeconds, s > 0 {
            if s % 60 == 0 { durationField.stringValue = "\(s / 60)"; durationUnitPopUp.selectItem(at: 1) }
            else { durationField.stringValue = "\(s)"; durationUnitPopUp.selectItem(at: 0) }
        } else { durationField.stringValue = "" }
        if case .setVirtualSensor(let a)? = automation.actions.first {
            if let idx = deviceOptions.firstIndex(where: { $0.id == a.deviceId }) {
                devicePopUp.selectItem(at: idx); deviceChanged()
            }
            rePulseSwitch.state = a.rePulse.enabled ? .on : .off
            let i = a.rePulse.intervalSeconds
            if i % 60 == 0 { rePulseField.stringValue = "\(i / 60)"; rePulseUnitPopUp.selectItem(at: 1) }
            else { rePulseField.stringValue = "\(i)"; rePulseUnitPopUp.selectItem(at: 0) }
        }
        setFormVisible(true)
    }

    @objc private func cancelForm() { editingAutomationId = nil; setFormVisible(false) }

    @objc private func saveAutomation() {
        let durUnit = durationUnitPopUp.indexOfSelectedItem == 1 ? 60 : 1
        let durationSeconds = max(0, Int(durationField.stringValue) ?? 0) * durUnit
        let triggerIdx = triggerPopUp.indexOfSelectedItem
        let trigger: AccessoryStateTrigger? = (triggerIdx >= 0 && triggerIdx < triggerOptions.count) ? {
            let o = triggerOptions[triggerIdx]
            return AccessoryStateTrigger(characteristicId: o.characteristicId, accessoryName: o.accessoryName,
                characteristicLabel: o.label, comparator: .equal, value: statePopUp.indexOfSelectedItem == 0 ? 1 : 0)
        }() : nil
        let deviceIdx = devicePopUp.indexOfSelectedItem
        let deviceId: UUID? = (deviceIdx >= 0 && deviceIdx < deviceOptions.count) ? deviceOptions[deviceIdx].id : nil
        let pulseUnit = rePulseUnitPopUp.indexOfSelectedItem == 1 ? 60 : 1
        let pulseInterval = max(1, (Int(rePulseField.stringValue) ?? 5) * pulseUnit)

        let draft = AutomationDraft(id: editingAutomationId, name: nameField.stringValue, trigger: trigger,
            durationSeconds: durationSeconds, actionDeviceId: deviceId,
            rePulseEnabled: rePulseSwitch.state == .on, rePulseInterval: pulseInterval)

        if let err = draft.validationError() { showFormError(err); return }
        AutomationStore.shared.upsert(draft.build())
        AutomationEngine.shared.reload()
        editingAutomationId = nil
        setFormVisible(false)
        rebuildAutomationsList()
    }

    @objc private func automationEnabledChanged(_ sender: NSSwitch) {
        guard let s = sender.identifier?.rawValue, let id = UUID(uuidString: s) else { return }
        AutomationStore.shared.setEnabled(sender.state == .on, id: id)
        AutomationEngine.shared.reload()
    }

    @objc private func editAutomation(_ sender: NSButton) {
        guard let s = sender.identifier?.rawValue, let id = UUID(uuidString: s),
              let automation = AutomationStore.shared.automation(id: id) else { return }
        showEditForm(automation)
    }

    @objc private func removeAutomation(_ sender: NSButton) {
        guard let s = sender.identifier?.rawValue, let id = UUID(uuidString: s),
              let automation = AutomationStore.shared.automation(id: id) else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "settings.automations.delete_alert.title", defaultValue: "Delete \"\(automation.name)\"?", bundle: .macOSBridge)
        alert.informativeText = String(localized: "settings.automations.delete_alert.message", defaultValue: "This automation will be removed.", bundle: .macOSBridge)
        alert.addButton(withTitle: String(localized: "common.delete", defaultValue: "Delete", bundle: .macOSBridge))
        alert.addButton(withTitle: String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        AutomationStore.shared.remove(id: id)
        AutomationEngine.shared.reload()
        rebuildAutomationsList()
    }

    // MARK: - Observers

    private func observeNotifications() {
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged),
            name: AutomationStore.didChangeNotification, object: nil)
        // Also rebuild when virtual devices change, so a deleted sensor a automation
        // depends on shows as unresolved immediately (no restart).
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged),
            name: VirtualDeviceStore.didChangeNotification, object: nil)
    }
    @objc private func storeChanged() {
        DispatchQueue.main.async { [weak self] in self?.rebuildAutomationsList() }
    }

}
