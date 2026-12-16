//
//  WebhooksSection.swift
//  macOSBridge
//
//  Webhooks/CLI settings section for configuring the built-in HTTP server
//

import AppKit

class WebhooksSection: SettingsPane {

    private let enableSwitch = NSSwitch()
    private let statusLabel = SettingsRow.valueLabel()
    private let addressExample = CopyableExample(text: "–")
    private let portField = NSTextField()
    private let bindPopup = SettingsPopUpButton()
    private lazy var applyButton = button(
        String(localized: "settings.webhooks.apply", defaultValue: "Apply", bundle: .macOSBridge),
        action: #selector(applyTapped)
    )

    /// Example URLs ("<base>/<suffix>") refreshed whenever the bound address
    /// changes, so every example below reflects the live endpoint.
    private var examples: [(example: CopyableExample, suffix: String)] = []

    /// Everything below the switch.
    private var cards: [SettingsCardView] = []

    /// Whether what's below the switch can be used.
    private var isActive: Bool {
        ProStatusCache.shared.isPro && WebhookServer.isEnabled
    }

    /// Menu sentinel for the "Custom…" item in the Bind picker.
    private static let customBindSentinel = "__custom__"

    private let actions: [(name: String, path: String)] = [
        ("Toggle", "toggle/Office/Spotlights"),
        ("Turn on", "on/Kitchen/Light"),
        ("Turn off", "off/Bedroom/Lamp"),
        ("Brightness", "brightness/50/Office/Lamp"),
        ("Position", "position/75/Living%20Room/Blinds"),
        ("Temperature", "temp/22/Hallway/Thermostat"),
        ("Color", "color/120/100/Bedroom/Light"),
        ("Scene", "scene/Goodnight"),
        ("Lock", "lock/Front%20Door"),
        ("Unlock", "unlock/Front%20Door")
    ]

    private let readEndpoints: [(name: String, path: String)] = [
        ("Home status", "status"),
        ("List rooms", "list/rooms"),
        ("List devices", "list/devices"),
        ("List scenes", "list/scenes"),
        ("List groups", "list/groups"),
        ("Device info", "info/<Room>/<Device>"),
        ("Event stream (SSE)", "events")
    ]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
        updateUI()
        observeStatusChanges()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupContent() {
        addProBannerIfNeeded()

        addCard([
            mainSwitchRow(
                for: .webhooks,
                title: String(localized: "settings.webhooks.enable_server", defaultValue: "Enable server", bundle: .macOSBridge),
                subtitle: "Run a local HTTP server to control and query your HomeKit devices via GET requests. Use from any device on your network, or install the itsyhome CLI tool (brew install nickustinov/tap/itsyhome) and run itsyhome config to connect.",
                footer: LinkButton(title: "CLI documentation & source", url: URL(string: "https://github.com/nickustinov/itsyhome-cli")!, fontSize: 11),
                control: enableSwitch,
                action: #selector(enableSwitchChanged)
            )
        ])
        addServerCards()

        addHeader(String(localized: "settings.webhooks.control_actions", defaultValue: "Control actions (examples)", bundle: .macOSBridge))
        cards.append(addCard(actions.map(endpointRow)))

        addHeader(String(localized: "settings.webhooks.query_endpoints", defaultValue: "Query endpoints", bundle: .macOSBridge))
        cards.append(addCard(readEndpoints.map(endpointRow)))
    }

    /// Where the server is, then what it listens on.
    private func addServerCards() {
        portField.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        portField.alignment = .right
        portField.stringValue = "\(WebhookServer.configuredPort)"
        portField.target = self
        portField.action = #selector(portChanged)

        bindPopup.target = self
        bindPopup.action = #selector(bindPopupChanged)
        rebuildBindMenu()

        cards.append(addCard([
            SettingsRow(
                title: String(localized: "settings.webhooks.status_label", defaultValue: "Status", bundle: .macOSBridge),
                control: statusLabel
            ),
            exampleRow(
                String(localized: "settings.webhooks.address_label", defaultValue: "Address", bundle: .macOSBridge),
                example: addressExample
            ),
            SettingsRow(
                title: String(localized: "settings.webhooks.url_format", defaultValue: "URL format", bundle: .macOSBridge),
                control: SettingsRow.valueLabel("http://<ip>:<port>/<action>/<target>", monospaced: true)
            )
        ]))
        cards.append(addCard([
            fieldRow(
                String(localized: "settings.webhooks.port_label", defaultValue: "Port", bundle: .macOSBridge),
                field: portField,
                placeholder: "\(WebhookServer.defaultPort)",
                width: 70
            ),
            SettingsRow(
                title: String(localized: "settings.webhooks.bind_label", defaultValue: "Bind", bundle: .macOSBridge),
                subtitle: String(localized: "settings.webhooks.bind_hint", defaultValue: "Limit which network the server listens on. Changes take effect when you click Apply.", bundle: .macOSBridge),
                control: bindPopup
            ),
            // Applies both the port and the address
            SettingsRow(title: "", control: applyButton)
        ]))
    }

    private func endpointRow(name: String, path: String) -> SettingsRow {
        let example = CopyableExample(text: "\(addressString())/\(path)")
        examples.append((example: example, suffix: path))
        return exampleRow(name, example: example)
    }

    // MARK: - UI helpers

    private func addressString() -> String {
        let port = WebhookServer.configuredPort
        let host: String
        if let bind = WebhookServer.configuredBindAddress {
            // Bracket IPv6 literals for a valid URL.
            host = bind.contains(":") ? "[\(bind)]" : bind
        } else {
            host = WebhookServer.localIPAddress() ?? "localhost"
        }
        return "http://\(host):\(port)"
    }

    // MARK: - State management

    private func updateUI() {
        let isPro = ProStatusCache.shared.isPro

        enableSwitch.isEnabled = isPro
        enableSwitch.state = WebhookServer.isEnabled ? .on : .off

        // Ensure server is running if enabled
        if isActive && WebhookServer.shared.state == .stopped {
            WebhookServer.shared.start()
        }

        updateStatusDisplay()
    }

    private func updateStatusDisplay() {
        let state = WebhookServer.shared.state

        switch state {
        case .stopped:
            statusLabel.stringValue = String(localized: "settings.webhooks.stopped", defaultValue: "Stopped", bundle: .macOSBridge)
            statusLabel.textColor = .secondaryLabelColor
        case .running:
            statusLabel.stringValue = String(localized: "settings.webhooks.running", defaultValue: "Running", bundle: .macOSBridge)
            statusLabel.textColor = .systemGreen
        case .error(let message):
            statusLabel.stringValue = String(localized: "settings.webhooks.error", defaultValue: "Error: \(message)", bundle: .macOSBridge)
            statusLabel.textColor = .systemRed
        }
        statusLabel.toolTip = statusLabel.stringValue // a long error is shortened

        let isRunning: Bool = { if case .running = state { return true } else { return false } }()
        addressExample.text = isRunning ? addressString() : "–"
        addressExample.isCopyEnabled = isRunning

        refreshExampleURLs()
        portField.isEnabled = isActive
        bindPopup.isEnabled = isActive
        examples.forEach { $0.example.isCopyEnabled = isActive }
        cards.forEach { $0.isDimmed = !isActive }
        refreshApplyState()
    }

    /// Rewrite every example URL to the current endpoint so they track the
    /// bound address (e.g. switch from the LAN IP to 127.0.0.1).
    private func refreshExampleURLs() {
        let base = addressString()
        for entry in examples {
            entry.example.text = "\(base)/\(entry.suffix)"
        }
    }

    /// Enable Apply only when the persisted config differs from what the server
    /// is currently running (or when it errored, so the user can retry).
    private func refreshApplyState() {
        let server = WebhookServer.shared
        let changed = server.port != WebhookServer.configuredPort
            || server.bindAddress != WebhookServer.configuredBindAddress
        let errored: Bool = { if case .error = server.state { return true } else { return false } }()
        applyButton.isEnabled = isActive && (changed || errored)
    }

    /// Build the Bind picker from the addresses this Mac can actually bind to.
    private func rebuildBindMenu() {
        let menu = NSMenu()
        let current = WebhookServer.configuredBindAddress   // nil == all interfaces

        func add(_ title: String, value: String) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.representedObject = value
            menu.addItem(item)
        }

        add(String(localized: "settings.webhooks.bind_all", defaultValue: "All interfaces", bundle: .macOSBridge), value: "")
        add(String(localized: "settings.webhooks.bind_localhost", defaultValue: "This Mac only (127.0.0.1)", bundle: .macOSBridge), value: "127.0.0.1")

        let detected = WebhookServer.localIPAddresses().filter { $0.ip != "127.0.0.1" }
        if !detected.isEmpty {
            menu.addItem(.separator())
            for entry in detected { add("\(entry.label) – \(entry.ip)", value: entry.ip) }
        }

        // Surface a configured custom address that isn't one of the detected ones.
        if let current, current != "127.0.0.1", !detected.contains(where: { $0.ip == current }) {
            menu.addItem(.separator())
            add(current, value: current)
        }

        menu.addItem(.separator())
        add(String(localized: "settings.webhooks.bind_custom", defaultValue: "Custom…", bundle: .macOSBridge), value: Self.customBindSentinel)

        bindPopup.menu = menu
        let target = current ?? ""
        if let match = menu.items.first(where: { ($0.representedObject as? String) == target }) {
            bindPopup.select(match)
        } else {
            bindPopup.selectItem(at: 0)
        }
    }

    private func observeStatusChanges() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(statusDidChange),
            name: WebhookServer.statusChangedNotification,
            object: nil
        )
    }

    // MARK: - Actions

    @objc private func enableSwitchChanged(_ sender: NSSwitch) {
        let enabled = sender.state == .on
        UserDefaults.standard.set(enabled, forKey: WebhookServer.enabledKey)

        if enabled {
            WebhookServer.shared.start()
        } else {
            WebhookServer.shared.stop()
        }
        updateStatusDisplay()
    }

    @objc private func portChanged(_ sender: NSTextField) {
        guard let port = UInt16(sender.stringValue), port > 0 else {
            sender.stringValue = "\(WebhookServer.configuredPort)"
            return
        }
        UserDefaults.standard.set(Int(port), forKey: WebhookServer.portKey)
        refreshApplyState()
    }

    @objc private func bindPopupChanged(_ sender: NSPopUpButton) {
        guard let value = sender.selectedItem?.representedObject as? String else { return }

        if value == Self.customBindSentinel {
            promptCustomBindAddress()
            return
        }

        if value.isEmpty {
            UserDefaults.standard.removeObject(forKey: WebhookServer.bindAddressKey)
        } else {
            UserDefaults.standard.set(value, forKey: WebhookServer.bindAddressKey)
        }
        refreshApplyState()
    }

    /// Ask for a literal IP the picker can't offer (e.g. a VPN/mesh address that
    /// isn't up yet). Validated with the same `inet_pton` check as the server.
    private func promptCustomBindAddress() {
        let alert = NSAlert()
        alert.messageText = String(localized: "settings.webhooks.bind_custom_title", defaultValue: "Enter an IP address", bundle: .macOSBridge)
        alert.informativeText = String(localized: "settings.webhooks.bind_custom_message", defaultValue: "A local IPv4 or IPv6 address this Mac can bind to.", bundle: .macOSBridge)

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.stringValue = WebhookServer.configuredBindAddress ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "common.ok", defaultValue: "OK", bundle: .macOSBridge))
        alert.addButton(withTitle: String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge))

        if alert.runModal() == .alertFirstButtonReturn {
            let trimmed = field.stringValue.trimmingCharacters(in: .whitespaces)
            if WebhookServer.isValidIPAddress(trimmed) {
                UserDefaults.standard.set(trimmed, forKey: WebhookServer.bindAddressKey)
            } else if !trimmed.isEmpty {
                let err = NSAlert()
                err.messageText = String(localized: "settings.webhooks.bind_invalid", defaultValue: "Not a valid IP address", bundle: .macOSBridge)
                err.informativeText = trimmed
                err.runModal()
            }
        }

        // Re-sync the picker to whatever ended up persisted (selection or revert).
        rebuildBindMenu()
        refreshApplyState()
    }

    @objc private func applyTapped(_ sender: NSButton) {
        WebhookServer.shared.applyConfiguration()
        rebuildBindMenu()
        updateStatusDisplay()
    }

    @objc private func statusDidChange() {
        DispatchQueue.main.async { [weak self] in
            self?.updateStatusDisplay()
        }
    }
}
