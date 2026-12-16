//
//  MenuSection.swift
//  macOSBridge
//
//  What the menu shows, and how
//

import AppKit
import Combine

class MenuSection: SettingsPane {

    private let autoGroupsSwitch = NSSwitch()
    private let simpleLightSwitch = NSSwitch()
    private let sensorSummarySwitch = NSSwitch()
    private let temperaturePopUp = SettingsPopUpButton()
    private let historySwitch = NSSwitch()
    private let historyProBadge = ProBadge()
    private var cancellables = Set<AnyCancellable>()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
        loadPreferences()
        setupBindings()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupContent() {
        addCard([
            switchRow(
                String(localized: "settings.advanced.auto_groups", defaultValue: "Auto groups", bundle: .macOSBridge),
                subtitle: String(localized: "settings.advanced.auto_groups_subtitle", defaultValue: "Group similar devices (All lights, All blinds, ...) for one-click control, in the menu and in each room.", bundle: .macOSBridge),
                control: autoGroupsSwitch,
                action: #selector(autoGroupsSwitchChanged)
            ),
            switchRow(
                String(localized: "settings.general.simple_light_controls", defaultValue: "Simple light controls", bundle: .macOSBridge),
                subtitle: String(localized: "settings.general.simple_light_controls_subtitle", defaultValue: "Hide brightness and colour controls for lights.", bundle: .macOSBridge),
                control: simpleLightSwitch,
                action: #selector(simpleLightSwitchChanged)
            )
        ])

        temperaturePopUp.addItems(withTitles: [
            String(localized: "settings.general.temperature_system", defaultValue: "System default", bundle: .macOSBridge),
            String(localized: "settings.general.temperature_celsius", defaultValue: "Celsius (°C)", bundle: .macOSBridge),
            String(localized: "settings.general.temperature_fahrenheit", defaultValue: "Fahrenheit (°F)", bundle: .macOSBridge)
        ])
        addCard([
            popUpRow(
                String(localized: "settings.general.temperature_units", defaultValue: "Temperature units", bundle: .macOSBridge),
                control: temperaturePopUp,
                action: #selector(temperatureUnitChanged)
            ),
            switchRow(
                String(localized: "settings.advanced.sensor_summary", defaultValue: "Summarise temperature and humidity", bundle: .macOSBridge),
                subtitle: String(localized: "settings.advanced.sensor_summary_subtitle", defaultValue: "When off, shows each sensor individually.", bundle: .macOSBridge),
                control: sensorSummarySwitch,
                action: #selector(sensorSummarySwitchChanged)
            )
        ])

        addCard([
            switchRow(
                String(localized: "settings.advanced.history", defaultValue: "Record sensor history", bundle: .macOSBridge),
                badge: historyProBadge,
                subtitle: String(localized: "settings.advanced.history_subtitle", defaultValue: "Keeps 30 days of temperature, humidity and sensor changes. Hover a sensor in the menu to see its chart.", bundle: .macOSBridge),
                control: historySwitch,
                action: #selector(historySwitchChanged(_:))
            ),
            SettingsRow(
                title: String(localized: "settings.advanced.history_clear_label", defaultValue: "Stored history", bundle: .macOSBridge),
                control: button(clearHistoryTitle, action: #selector(clearHistory))
            )
        ])
    }

    private var clearHistoryTitle: String {
        String(localized: "settings.advanced.history_clear", defaultValue: "Clear history", bundle: .macOSBridge)
    }

    private func loadPreferences() {
        switch PreferencesManager.shared.temperatureUnit {
        case "celsius": temperaturePopUp.selectItem(at: 1)
        case "fahrenheit": temperaturePopUp.selectItem(at: 2)
        default: temperaturePopUp.selectItem(at: 0)
        }
        simpleLightSwitch.state = PreferencesManager.shared.simpleLightControls ? .on : .off
        sensorSummarySwitch.state = PreferencesManager.shared.sensorSummary ? .on : .off
        autoGroupsSwitch.state = PreferencesManager.shared.autoGroupsEnabled ? .on : .off
        historySwitch.state = PreferencesManager.shared.historyEnabled ? .on : .off
        // History is a Pro feature; disable (not hide) the switch for free
        // users so it can't look functional while the store refuses to record.
        historySwitch.isEnabled = ProStatusCache.shared.isPro
        historyProBadge.isHidden = ProStatusCache.shared.isPro
    }

    private func setupBindings() {
        // The section is cached for the window's lifetime, so the Pro gate
        // must track purchases made after this pane was first shown.
        ProStatusCache.effectiveStatus(on: ProManager.shared.$isPro)
            .sink { [weak self] isPro in
                self?.historySwitch.isEnabled = isPro
                self?.historyProBadge.isHidden = isPro
            }
            .store(in: &cancellables)
    }

    @objc private func temperatureUnitChanged(_ sender: NSPopUpButton) {
        let values = ["system", "celsius", "fahrenheit"]
        PreferencesManager.shared.temperatureUnit = values[sender.indexOfSelectedItem]
    }

    @objc private func simpleLightSwitchChanged(_ sender: NSSwitch) {
        PreferencesManager.shared.simpleLightControls = sender.state == .on
    }

    @objc private func sensorSummarySwitchChanged(_ sender: NSSwitch) {
        PreferencesManager.shared.sensorSummary = sender.state == .on
    }

    @objc private func autoGroupsSwitchChanged(_ sender: NSSwitch) {
        PreferencesManager.shared.autoGroupsEnabled = sender.state == .on
    }

    @objc private func historySwitchChanged(_ sender: NSSwitch) {
        PreferencesManager.shared.historyEnabled = sender.state == .on
    }

    /// Asks first: up to 30 days of readings can't be brought back.
    @objc private func clearHistory() {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "settings.advanced.history_clear_confirm", defaultValue: "Clear the stored sensor history?", bundle: .macOSBridge)
        alert.addButton(withTitle: clearHistoryTitle).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge))
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            HistoryStore.shared.clearAll()
        }
    }
}
