//
//  SensorsSection.swift
//  macOSBridge
//
//  Settings pane for everything this Mac shares with the home: one switch, how
//  it's going, the Mac's own sensors and, with Apple Home, virtual sensors and
//  the automations that set them.
//

import AppKit

/// A part of the Sensors pane, greyed out while it isn't active.
protocol SensorsPart: SettingsPane {
    var isActive: Bool { get set }
}

final class SensorsSection: SettingsPane, HomeDataPane {

    /// Whether what's below the switch can be used.
    static var isActive: Bool {
        ProStatusCache.shared.isPro && PreferencesManager.shared.sensorSharingEnabled
    }

    /// What the status row says, and the button next to it.
    struct Status {

        enum Action {
            case pair
            case resetPairing
            case retry

            var title: String {
                switch self {
                case .pair: return String(localized: "settings.sensors.action.pair", defaultValue: "Pair…", bundle: .macOSBridge)
                case .resetPairing: return HomeKitPairingPanel.resetTitle
                case .retry: return String(localized: "settings.mac_sensors.action.retry", defaultValue: "Retry", bundle: .macOSBridge)
                }
            }
        }

        let text: String
        let color: NSColor
        var action: Action?
        /// Shown on a line of its own, since it can be longer than the row.
        var error: String?
    }

    let mainSwitch = NSSwitch()

    let statusLabel = SettingsRow.valueLabel()
    let actionButton = NSButton()
    private(set) var errorRow: SettingsRow!
    private var statusCard: SettingsCardView!
    private(set) var status = Status(text: "", color: .secondaryLabelColor)

    /// What can be shared, below the status. Virtual sensors and the automations
    /// that set them depend on the Apple Home -> HomeKit notify -> Itsyhome
    /// round trip, which Home Assistant doesn't have.
    private(set) var parts: [SensorsPart] = []

    private let isHomeKit = PlatformManager.shared.selectedPlatform != .homeAssistant

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
        observeNotifications()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    func configure(with data: MenuData) {
        parts.forEach { ($0 as? HomeDataPane)?.configure(with: data) }
    }

    // MARK: - Layout

    private func setupContent() {
        addProBannerIfNeeded()

        mainSwitch.isEnabled = ProStatusCache.shared.isPro
        addCard([
            mainSwitchRow(
                for: .sensors,
                title: isHomeKit
                    ? String(localized: "settings.sensors.share_homekit", defaultValue: "Share with Apple Home", bundle: .macOSBridge)
                    : String(localized: "settings.sensors.share_home_assistant", defaultValue: "Share with Home Assistant", bundle: .macOSBridge),
                subtitle: String(localized: "settings.sensors.description", defaultValue: "Adds sensors from this Mac to your home, for your automations to use.", bundle: .macOSBridge),
                control: mainSwitch,
                action: #selector(mainSwitchChanged)
            )
        ])

        actionButton.bezelStyle = .rounded
        actionButton.target = self
        actionButton.action = #selector(actionTapped)
        errorRow = noteRow("")
        errorRow.titleLabel.textColor = .systemRed
        statusCard = addCard([
            SettingsRow(
                title: String(localized: "settings.mac_sensors.status_label", defaultValue: "Status", bundle: .macOSBridge),
                control: SettingsRow.controls([statusLabel, actionButton])
            ),
            errorRow
        ])

        parts = isHomeKit ? [MacSensorsSection(), VirtualSensorsSection(), AutomationsSection()] : [MacSensorsSection()]
        parts.forEach { addFullWidth($0) }

        update()
    }

    private func update() {
        mainSwitch.state = PreferencesManager.shared.sensorSharingEnabled ? .on : .off
        statusCard.isDimmed = !Self.isActive
        parts.forEach { $0.isActive = Self.isActive }
        show(currentStatus)
    }

    // MARK: - Status

    func show(_ status: Status) {
        self.status = status
        statusLabel.stringValue = status.text
        statusLabel.textColor = status.color
        actionButton.title = status.action?.title ?? ""
        actionButton.isHidden = status.action == nil
        errorRow.titleLabel.stringValue = status.error ?? ""
        errorRow.isHidden = status.error == nil
    }

    private var currentStatus: Status {
        guard Self.isActive else {
            return Status(
                text: String(localized: "settings.mac_sensors.status.off", defaultValue: "Off", bundle: .macOSBridge),
                color: .secondaryLabelColor
            )
        }
        let hasVirtualSensors = isHomeKit && !VirtualDeviceStore.shared.devices.isEmpty
        guard PreferencesManager.shared.anyMacSensorEnabled || hasVirtualSensors else {
            return Status(
                text: String(localized: "settings.mac_sensors.status.no_sensors", defaultValue: "Waiting – turn on a sensor to start", bundle: .macOSBridge),
                color: .systemOrange
            )
        }
        return isHomeKit ? bridgeStatus : homeAssistantStatus
    }

    private var bridgeStatus: Status {
        let stopped = String(localized: "settings.homekit_bridge.status.stopped", defaultValue: "Stopped", bundle: .macOSBridge)
        switch VirtualBridgeService.shared.status {
        case .starting:
            return Status(
                text: String(localized: "settings.sensors.status.starting", defaultValue: "Starting…", bundle: .macOSBridge),
                color: .secondaryLabelColor
            )
        case .running where VirtualBridgeService.shared.isPaired:
            return Status(
                text: String(localized: "settings.sensors.status.shared_homekit", defaultValue: "Shared with Apple Home", bundle: .macOSBridge),
                color: .systemGreen,
                action: .resetPairing
            )
        case .running:
            return Status(
                text: String(localized: "settings.mac_sensors.status.bridge_unpaired", defaultValue: "Not paired with Apple Home", bundle: .macOSBridge),
                color: .systemOrange,
                action: .pair
            )
        case .stopped:
            return Status(text: stopped, color: .systemRed, action: .retry)
        case .error(let message):
            return Status(text: stopped, color: .systemRed, action: .retry, error: message)
        }
    }

    private var homeAssistantStatus: Status {
        switch MacSensorsManager.shared.haStatus {
        case .connected:
            return Status(
                text: String(localized: "settings.sensors.status.shared_home_assistant", defaultValue: "Shared with Home Assistant", bundle: .macOSBridge),
                color: .systemGreen
            )
        case .idle:
            return Status(
                text: String(localized: "settings.mac_sensors.status.ha_connecting", defaultValue: "Connecting to Home Assistant…", bundle: .macOSBridge),
                color: .secondaryLabelColor
            )
        case .error(let message):
            return Status(
                text: String(localized: "settings.home_assistant.not_connected", defaultValue: "Not connected", bundle: .macOSBridge),
                color: .systemRed,
                action: .retry,
                error: message
            )
        }
    }

    // MARK: - Actions

    @objc private func mainSwitchChanged(_ sender: NSSwitch) {
        MacSensorsManager.shared.setSharing(sender.state == .on)
        update()
    }

    @objc private func actionTapped() {
        switch status.action {
        case .pair:
            window?.beginSheet(HomeKitPairingPanel().makeSheet())
        case .resetPairing:
            HomeKitPairingPanel.confirmReset(over: window)
        case .retry where isHomeKit:
            VirtualBridgeService.shared.startIfEnabled()
        case .retry:
            MacSensorsManager.shared.retryHomeAssistantSync()
        case nil:
            break
        }
    }

    // MARK: - Notifications

    private func observeNotifications() {
        for name in [
            MacSensorsManager.stateChangedNotification,
            VirtualBridgeService.statusChangedNotification,
            HAMacSensorPublisher.statusChangedNotification,
            VirtualDeviceStore.didChangeNotification
        ] {
            NotificationCenter.default.addObserver(self, selector: #selector(handleChange), name: name, object: nil)
        }
    }

    @objc private func handleChange() {
        DispatchQueue.main.async { [weak self] in self?.update() }
    }
}
