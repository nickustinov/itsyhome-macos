//
//  MacSensorsSection.swift
//  macOSBridge
//
//  The Mac's own sensors on the Sensors pane: a switch per sensor with its live
//  state, the options of the microphone and activity sensors, and the consent
//  question before the first one is turned on.
//

import AppKit

final class MacSensorsSection: SettingsPane, SensorsPart {

    var isActive = SensorsSection.isActive {
        didSet {
            if isActive != oldValue { syncFromState() }
        }
    }

    private var card: SettingsCardView!
    private let microphoneSwitch = NSSwitch()
    let cameraSwitch = NSSwitch()
    private let activeSwitch = NSSwitch()

    let microphoneStateLabel = SettingsRow.valueLabel()
    let cameraStateLabel = SettingsRow.valueLabel()
    let activeStateLabel = SettingsRow.valueLabel()

    private(set) var excludedAppsButton: NSButton!
    let idlePopUp = SettingsPopUpButton()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
        NotificationCenter.default.addObserver(self, selector: #selector(handleStateUpdate), name: MacSensorsManager.stateChangedNotification, object: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - Layout

    private func setupContent() {
        excludedAppsButton = button(String(localized: "common.edit", defaultValue: "Edit…", bundle: .macOSBridge), action: #selector(editExcludedApps))
        fillIdlePopUp()

        addHeader(String(localized: "settings.sensors.this_mac", defaultValue: "This Mac", bundle: .macOSBridge))
        card = addCard([
            makeSensorRow(.microphone, toggle: microphoneSwitch, stateLabel: microphoneStateLabel),
            SettingsRow(
                title: String(localized: "settings.mac_sensors.excluded_header", defaultValue: "Excluded apps", bundle: .macOSBridge),
                subtitle: String(localized: "settings.mac_sensors.excluded_note", defaultValue: "Apps and virtual audio devices ignored by the microphone sensor.", bundle: .macOSBridge),
                control: excludedAppsButton
            ),
            makeSensorRow(.camera, toggle: cameraSwitch, stateLabel: cameraStateLabel),
            makeSensorRow(.active, toggle: activeSwitch, stateLabel: activeStateLabel),
            popUpRow(
                String(localized: "settings.mac_sensors.idle_time_label", defaultValue: "Idle time", bundle: .macOSBridge),
                subtitle: String(localized: "settings.mac_sensors.idle_time_subtitle", defaultValue: "Not in use after this long without keyboard or mouse input.", bundle: .macOSBridge),
                control: idlePopUp,
                action: #selector(idleTimeChanged)
            )
        ])

        syncFromState()
    }

    private func makeSensorRow(_ kind: MacSensorKind, toggle: NSSwitch, stateLabel: NSTextField) -> SettingsRow {
        toggle.controlSize = .mini
        toggle.target = self
        toggle.action = #selector(sensorSwitchChanged(_:))
        toggle.identifier = NSUserInterfaceItemIdentifier(kind.rawValue)
        // A long description wraps rather than shortening the state
        stateLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        let subtitle: String
        if !kind.isSupportedOnCurrentOS && kind == .microphone {
            subtitle = String(localized: "settings.mac_sensors.microphone.requires_14_2", defaultValue: "Requires macOS 14.2 or later.", bundle: .macOSBridge)
        } else {
            subtitle = kind.subtitle
        }

        return SettingsRow(
            title: kind.displayName,
            subtitle: subtitle,
            control: SettingsRow.controls([stateLabel, toggle])
        )
    }

    private func fillIdlePopUp() {
        for minutes in PreferencesManager.macSensorIdleMinuteOptions {
            let label = minutes == 1
                ? String(localized: "settings.mac_sensors.idle.one_minute", defaultValue: "1 minute", bundle: .macOSBridge)
                : String(localized: "settings.mac_sensors.idle.n_minutes", defaultValue: "\(minutes) minutes", bundle: .macOSBridge)
            idlePopUp.addItem(withTitle: label)
            idlePopUp.lastItem?.tag = minutes
        }
        if !idlePopUp.selectItem(withTag: PreferencesManager.shared.macSensorIdleMinutes) {
            idlePopUp.selectItem(withTag: PreferencesManager.defaultMacSensorIdleMinutes)
        }
    }

    // MARK: - Sync & display

    private func syncFromState() {
        let snapshot = MacSensorsManager.shared.snapshot
        sync(.microphone, toggle: microphoneSwitch, stateLabel: microphoneStateLabel, isInUse: snapshot.microphone)
        sync(.camera, toggle: cameraSwitch, stateLabel: cameraStateLabel, isInUse: snapshot.camera)
        sync(.active, toggle: activeSwitch, stateLabel: activeStateLabel, isInUse: snapshot.active)
        excludedAppsButton.isEnabled = isWatching(.microphone)
        idlePopUp.isEnabled = isWatching(.active)
        card.isDimmed = !isActive
    }

    private func isWatching(_ kind: MacSensorKind) -> Bool {
        isActive && PreferencesManager.shared.chosenMacSensors.contains(kind)
    }

    private func sync(_ kind: MacSensorKind, toggle: NSSwitch, stateLabel: NSTextField, isInUse: Bool) {
        toggle.state = PreferencesManager.shared.chosenMacSensors.contains(kind) ? .on : .off
        toggle.isEnabled = isActive && kind.isSupportedOnCurrentOS
        stateLabel.isHidden = !isWatching(kind)
        stateLabel.stringValue = MacSensorKind.stateWord(isInUse: isInUse)
        stateLabel.textColor = isInUse ? .systemGreen : .secondaryLabelColor
    }

    @objc private func handleStateUpdate() {
        DispatchQueue.main.async { [weak self] in self?.syncFromState() }
    }

    // MARK: - Actions

    @objc private func sensorSwitchChanged(_ sender: NSSwitch) {
        guard let raw = sender.identifier?.rawValue,
              let kind = MacSensorKind(rawValue: raw) else { return }

        let turningOn = sender.state == .on

        if turningOn && !PreferencesManager.shared.macSensorsConsentGiven {
            guard presentConsentAlert() else {
                sender.state = .off
                return
            }
            PreferencesManager.shared.macSensorsConsentGiven = true
        }

        PreferencesManager.shared.setMacSensorChosen(kind, turningOn)
        MacSensorsManager.shared.refreshConfiguration()
        syncFromState()
    }

    private func presentConsentAlert() -> Bool {
        let alert = NSAlert()
        alert.messageText = String(
            localized: "settings.mac_sensors.consent.title",
            defaultValue: "Share Mac status with your home?",
            bundle: .macOSBridge
        )
        alert.informativeText = String(
            localized: "settings.mac_sensors.consent.message",
            defaultValue: "Share this Mac's camera, microphone and activity status with your home, so automations can react – for example, turn on a light outside your office while you're on a call. Itsyhome only sees whether they're in use, never what they capture. The status goes only to your Apple Home or Home Assistant – never to me or anyone else. You can turn this off at any time.",
            bundle: .macOSBridge
        )
        alert.addButton(withTitle: String(localized: "settings.mac_sensors.consent.confirm", defaultValue: "Share Mac status", bundle: .macOSBridge))
        alert.addButton(withTitle: String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge))
        return alert.runModal() == .alertFirstButtonReturn
    }

    @objc private func editExcludedApps() {
        window?.beginSheet(MicrophoneExclusionsPanel().makeSheet())
    }

    @objc private func idleTimeChanged() {
        guard let minutes = idlePopUp.selectedItem?.tag, minutes > 0 else { return }
        PreferencesManager.shared.macSensorIdleMinutes = minutes
        MacSensorsManager.shared.refreshConfiguration()
    }
}
