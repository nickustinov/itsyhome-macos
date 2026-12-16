//
//  NetworksSection.swift
//  macOSBridge
//
//  Settings section for SSID-based auto-switching
//

import AppKit
import CoreLocation

class NetworksSection: SettingsPane, HomeDataPane {

    private let enableSwitch = NSSwitch()
    private let ssidLabel = SettingsRow.valueLabel()
    private var currentNetworkCard: NSView!
    private var permissionDeniedCard: NSView!
    private var menuData: MenuData?

    // Rules list, replaced by the form while a rule is being added
    private var rulesHeader: NSView!
    private var rulesCard: SettingsCardView!
    private var addRuleButtons: NSView!
    private var formCard: NSView!
    private var formButtons: NSView!
    private var isAddingRule = false

    private let ssidField = NSTextField()
    private let targetPopUp = SettingsPopUpButton()
    private let targetURLField = NSTextField()
    private let targetTokenField = NSSecureTextField()
    private var isAddingHomeKitRule: Bool {
        PlatformManager.shared.selectedPlatform == .homeKit
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
        loadState()
        setupNotifications()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func configure(with data: MenuData) {
        self.menuData = data
        rebuildRulesList()
    }

    // MARK: - Setup

    private func setupNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAuthorizationChange),
            name: NetworkLocationManager.locationAuthorizationDidChange,
            object: nil
        )
    }

    @objc private func handleAuthorizationChange() {
        DispatchQueue.main.async { [weak self] in
            self?.updateVisibility()
        }
    }

    private func setupContent() {
        addProBannerIfNeeded()

        enableSwitch.isEnabled = ProStatusCache.shared.isPro
        addCard([
            mainSwitchRow(
                for: .networks,
                title: String(localized: "settings.networks.enable", defaultValue: "Auto-switch by WiFi network", bundle: .macOSBridge),
                subtitle: String(localized: "settings.networks.enable_subtitle", defaultValue: "Switch home or server based on your WiFi network.", bundle: .macOSBridge),
                control: enableSwitch,
                action: #selector(enableSwitchChanged)
            )
        ])

        currentNetworkCard = addCard([
            SettingsRow(
                title: String(localized: "settings.networks.current_network", defaultValue: "Current network", bundle: .macOSBridge),
                control: ssidLabel
            )
        ])

        permissionDeniedCard = addCard([
            SettingsRow(
                title: String(localized: "settings.networks.permission_denied", defaultValue: "Location access is required to read your WiFi network name. Grant permission in System Settings \u{2192} Privacy & Security \u{2192} Location Services.", bundle: .macOSBridge),
                footer: button(
                    String(localized: "settings.networks.open_settings", defaultValue: "Open System Settings", bundle: .macOSBridge),
                    action: #selector(openSystemSettings)
                )
            )
        ])

        rulesHeader = addHeader(String(localized: "settings.networks.rules", defaultValue: "Rules", bundle: .macOSBridge))
        rulesCard = addCard([])
        addRuleButtons = addButtons([
            button(String(localized: "settings.networks.add_rule", defaultValue: "Add rule", bundle: .macOSBridge), action: #selector(showAddRuleForm))
        ])
        setupAddRuleForm()
    }

    @objc private func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    private func setupAddRuleForm() {
        var rows = [
            fieldRow(
                String(localized: "settings.networks.ssid", defaultValue: "WiFi network", bundle: .macOSBridge),
                field: ssidField,
                placeholder: "SSID"
            )
        ]
        if isAddingHomeKitRule {
            rows.append(popUpRow(String(localized: "settings.networks.home", defaultValue: "Home", bundle: .macOSBridge), control: targetPopUp))
        } else {
            rows.append(fieldRow(
                String(localized: "settings.networks.server_url", defaultValue: "Server URL", bundle: .macOSBridge),
                field: targetURLField,
                placeholder: "http://192.168.1.50:8123"
            ))
            rows.append(fieldRow(
                String(localized: "settings.networks.access_token", defaultValue: "Access token", bundle: .macOSBridge),
                field: targetTokenField,
                placeholder: String(localized: "settings.networks.token_placeholder", defaultValue: "Optional – uses default if empty", bundle: .macOSBridge)
            ))
        }
        formCard = addCard(rows)

        let saveButton = button(String(localized: "common.save", defaultValue: "Save", bundle: .macOSBridge), action: #selector(saveRule))
        saveButton.keyEquivalent = "\r"
        formButtons = addButtons([
            button(String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge), action: #selector(cancelAddRule)),
            saveButton
        ])
    }

    // MARK: - State

    private func loadState() {
        enableSwitch.state = PreferencesManager.shared.networkAutoSwitchEnabled ? .on : .off
        rebuildRulesList()
        updateVisibility()
    }

    private func updateVisibility() {
        let enabled = PreferencesManager.shared.networkAutoSwitchEnabled
        let hasPermission = NetworkLocationManager.shared.hasLocationPermission
        let permissionNotDetermined = NetworkLocationManager.shared.locationAuthorizationStatus == .notDetermined

        currentNetworkCard.isHidden = !enabled || (!hasPermission && !permissionNotDetermined)
        permissionDeniedCard.isHidden = !enabled || hasPermission || permissionNotDetermined

        rulesHeader.isHidden = !enabled
        rulesCard.isHidden = !enabled || isAddingRule
        addRuleButtons.isHidden = !enabled || isAddingRule
        formCard.isHidden = !enabled || !isAddingRule
        formButtons.isHidden = !enabled || !isAddingRule

        ssidLabel.stringValue = NetworkLocationManager.shared.currentSSID
            ?? String(localized: "settings.networks.no_network", defaultValue: "Not connected", bundle: .macOSBridge)
    }

    // MARK: - Rules list

    private func rebuildRulesList() {
        let rows: [NSView]
        switch PlatformManager.shared.selectedPlatform {
        case .homeKit:
            rows = PreferencesManager.shared.homeKitNetworkRules.map {
                createRuleRow(ssid: $0.ssid, target: $0.homeName, ruleId: $0.id, removeAction: #selector(removeHomeKitRuleAction(_:)))
            }
        case .homeAssistant:
            rows = PreferencesManager.shared.haNetworkRules.map {
                let target = $0.accessToken != nil ? "\($0.serverURL) + token" : $0.serverURL
                return createRuleRow(ssid: $0.ssid, target: target, ruleId: $0.id, removeAction: #selector(removeHARuleAction(_:)))
            }
        case .none:
            rows = []
        }
        rulesCard.setRows(rows.isEmpty
            ? [noteRow(String(localized: "settings.networks.no_rules", defaultValue: "No rules configured.", bundle: .macOSBridge))]
            : rows)
    }

    private func createRuleRow(ssid: String, target: String, ruleId: UUID, removeAction: Selector) -> SettingsRow {
        let remove = iconButton(
            "x-circle",
            label: String(localized: "common.delete", defaultValue: "Delete", bundle: .macOSBridge),
            action: removeAction,
            id: ruleId
        )
        return SettingsRow(title: ssid, control: SettingsRow.controls([SettingsRow.valueLabel(target), remove]))
    }

    // MARK: - Actions

    @objc private func enableSwitchChanged(_ sender: NSSwitch) {
        let enabled = sender.state == .on
        PreferencesManager.shared.networkAutoSwitchEnabled = enabled

        if enabled {
            let status = NetworkLocationManager.shared.locationAuthorizationStatus
            if status == .notDetermined {
                NetworkLocationManager.shared.requestLocationPermission()
            } else if NetworkLocationManager.shared.hasLocationPermission {
                NetworkLocationManager.shared.startMonitoring()
            }
        } else {
            NetworkLocationManager.shared.stopMonitoring()
        }

        updateVisibility()
    }

    private func setAddingRule(_ adding: Bool) {
        isAddingRule = adding
        updateVisibility()
    }

    @objc private func showAddRuleForm() {
        ssidField.stringValue = NetworkLocationManager.shared.currentSSID ?? ""
        targetURLField.stringValue = ""
        targetTokenField.stringValue = ""

        targetPopUp.removeAllItems()
        for home in menuData?.homes ?? [] {
            targetPopUp.addItem(withTitle: home.name)
            targetPopUp.lastItem?.representedObject = home
        }

        setAddingRule(true)
        window?.makeFirstResponder(ssidField)
    }

    @objc private func cancelAddRule() {
        setAddingRule(false)
    }

    @objc private func saveRule() {
        let ssid = ssidField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !ssid.isEmpty else { return }

        if isAddingHomeKitRule {
            guard let home = targetPopUp.selectedItem?.representedObject as? HomeData else { return }
            let rule = HomeKitNetworkRule(id: UUID(), ssid: ssid, homeId: home.uniqueIdentifier, homeName: home.name)
            PreferencesManager.shared.addHomeKitRule(rule)
        } else {
            let url = targetURLField.stringValue.trimmingCharacters(in: .whitespaces)
            guard !url.isEmpty else { return }
            let token = targetTokenField.stringValue.trimmingCharacters(in: .whitespaces)
            let rule = HANetworkRule(id: UUID(), ssid: ssid, serverURL: url, accessToken: token.isEmpty ? nil : token)
            PreferencesManager.shared.addHARule(rule)
        }

        rebuildRulesList()
        setAddingRule(false)
    }

    @objc private func removeHomeKitRuleAction(_ sender: NSButton) {
        guard let idString = sender.identifier?.rawValue,
              let uuid = UUID(uuidString: idString) else { return }
        PreferencesManager.shared.removeHomeKitRule(id: uuid)
        rebuildRulesList()
    }

    @objc private func removeHARuleAction(_ sender: NSButton) {
        guard let idString = sender.identifier?.rawValue,
              let uuid = UUID(uuidString: idString) else { return }
        PreferencesManager.shared.removeHARule(id: uuid)
        rebuildRulesList()
    }
}
