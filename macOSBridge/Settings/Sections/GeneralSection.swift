//
//  GeneralSection.swift
//  macOSBridge
//
//  General settings section with Pro subscription
//

import AppKit
import Combine

class GeneralSection: SettingsPane {

    private let launchSwitch = NSSwitch()
    private let syncSwitch = NSSwitch()
    private var syncRow: SettingsRow!
    private let syncProBadge = ProBadge()

    // Pro section
    private var cancellables = Set<AnyCancellable>()
    private let proBadge = NSView()
    private let thankYouLabel = NSTextField()
    private var proSubtitleLabel: NSTextField!
    private var noSubscriptionsLabel: NSTextField!
    private var featuresGrid: NSView!
    private var buttonStack: NSStackView!
    private let buyButton = NSButton()
    private let restoreButton = NSButton()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
        setupProSection()
        loadPreferences()
        setupBindings()
        updateProVisibility()
        updateButtonTitles()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupContent() {
        addCard([
            SettingsRow(
                title: String(localized: "settings.general.platform", defaultValue: "Smart home platform", bundle: .macOSBridge),
                control: createPlatformPicker()
            )
        ])

        syncRow = switchRow(
            String(localized: "settings.general.icloud_sync", defaultValue: "iCloud sync", bundle: .macOSBridge),
            badge: syncProBadge,
            subtitle: syncDescription,
            control: syncSwitch,
            action: #selector(syncSwitchChanged)
        )
        addCard([
            switchRow(
                String(localized: "settings.general.launch_at_login", defaultValue: "Launch Itsyhome at login", bundle: .macOSBridge),
                control: launchSwitch,
                action: #selector(launchSwitchChanged)
            ),
            syncRow
        ])
    }

    private func createPlatformPicker() -> NSView {
        let pluginBundle = Bundle(for: GeneralSection.self)
        let currentPlatform = PlatformManager.shared.selectedPlatform

        let homeKitCard = PlatformCardButton(
            icon: pluginBundle.image(forResource: "homekit"),
            title: String(localized: "settings.general.homekit", defaultValue: "HomeKit", bundle: .macOSBridge),
            isSelected: currentPlatform == .homeKit
        )
        homeKitCard.onSelect = { [weak self] in self?.platformCardTapped(.homeKit) }

        let homeAssistantCard = PlatformCardButton(
            icon: pluginBundle.image(forResource: "ha"),
            title: String(localized: "settings.general.home_assistant", defaultValue: "Home Assistant", bundle: .macOSBridge),
            isSelected: currentPlatform == .homeAssistant
        )
        homeAssistantCard.onSelect = { [weak self] in self?.platformCardTapped(.homeAssistant) }

        return SettingsRow.controls([homeKitCard, homeAssistantCard])
    }

    private func platformCardTapped(_ newPlatform: SelectedPlatform) {
        let currentPlatform = PlatformManager.shared.selectedPlatform

        if newPlatform == currentPlatform {
            return
        }

        let alert = NSAlert()
        alert.messageText = String(localized: "alert.restart.title", defaultValue: "Restart required", bundle: .macOSBridge)
        alert.informativeText = String(localized: "alert.restart.message", defaultValue: "Switching platforms requires restarting Itsyhome. Any unsaved changes will be lost.", bundle: .macOSBridge)
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "alert.restart.confirm", defaultValue: "Restart app", bundle: .macOSBridge))
        alert.addButton(withTitle: String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge))

        if alert.runModal() == .alertFirstButtonReturn {
            // Don't clear HA credentials - let user switch back without re-entering them
            // Credentials are only cleared via Disconnect button in HA settings panel

            // Set new platform
            PlatformManager.shared.selectedPlatform = newPlatform

            // Restart the app
            restartApp()
        }
        // No need to revert - cards maintain their own state
    }

    private func restartApp() {
        let url = URL(fileURLWithPath: Bundle.main.resourcePath!)
        let path = url.deletingLastPathComponent().deletingLastPathComponent().absoluteString
        let task = Process()
        task.launchPath = "/usr/bin/open"
        task.arguments = ["-n", path]
        task.launch()
        NSApp.terminate(nil)
    }

    private func setupProSection() {
        let proBox = ProTintBoxView()

        // Main horizontal layout: icon | text content | buttons
        let mainRow = NSStackView()
        mainRow.orientation = .horizontal
        mainRow.spacing = 14
        mainRow.alignment = .top
        mainRow.translatesAutoresizingMaskIntoConstraints = false
        proBox.addSubview(mainRow)

        // App icon (top-aligned)
        let iconView = NSImageView()
        iconView.image = NSApp.applicationIconImage
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 48).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 48).isActive = true
        mainRow.addArrangedSubview(iconView)

        // Center text content
        let textContent = NSStackView()
        textContent.orientation = .vertical
        textContent.spacing = 4
        textContent.alignment = .leading

        // Title row with badge
        let titleRow = NSStackView()
        titleRow.orientation = .horizontal
        titleRow.spacing = 8
        titleRow.alignment = .centerY

        let titleLabel = NSTextField(labelWithString: String(localized: "settings.pro.title", defaultValue: "Itsyhome Pro", bundle: .macOSBridge))
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleRow.addArrangedSubview(titleLabel)

        // Pro badge (shown when active)
        proBadge.wantsLayer = true
        proBadge.layer?.backgroundColor = NSColor.systemGreen.cgColor
        proBadge.layer?.cornerRadius = 3
        proBadge.translatesAutoresizingMaskIntoConstraints = false
        proBadge.widthAnchor.constraint(equalToConstant: 44).isActive = true
        proBadge.heightAnchor.constraint(equalToConstant: 16).isActive = true

        let proBadgeLabel = NSTextField(labelWithString: "ACTIVE")
        proBadgeLabel.font = .systemFont(ofSize: 9, weight: .bold)
        proBadgeLabel.textColor = .white
        proBadgeLabel.translatesAutoresizingMaskIntoConstraints = false
        proBadge.addSubview(proBadgeLabel)
        NSLayoutConstraint.activate([
            proBadgeLabel.centerXAnchor.constraint(equalTo: proBadge.centerXAnchor),
            proBadgeLabel.centerYAnchor.constraint(equalTo: proBadge.centerYAnchor)
        ])
        titleRow.addArrangedSubview(proBadge)

        textContent.addArrangedSubview(titleRow)

        // Thank you label (shown when subscribed)
        thankYouLabel.stringValue = String(localized: "settings.pro.thank_you", defaultValue: "Thank you for your support!", bundle: .macOSBridge)
        thankYouLabel.font = .systemFont(ofSize: 12)
        thankYouLabel.textColor = .secondaryLabelColor
        thankYouLabel.isBezeled = false
        thankYouLabel.isEditable = false
        thankYouLabel.drawsBackground = false
        textContent.addArrangedSubview(thankYouLabel)

        // Subtitle (shown when not subscribed)
        proSubtitleLabel = NSTextField(labelWithString: String(localized: "settings.pro.subtitle", defaultValue: "Unlock the full power of your smart home.", bundle: .macOSBridge))
        proSubtitleLabel.font = .systemFont(ofSize: 12)
        proSubtitleLabel.textColor = .secondaryLabelColor
        textContent.addArrangedSubview(proSubtitleLabel)

        // No subscriptions label
        noSubscriptionsLabel = NSTextField(labelWithString: String(localized: "settings.pro.no_subscriptions", defaultValue: "No subscriptions \u{00B7} Purchase once, keep forever", bundle: .macOSBridge))
        noSubscriptionsLabel.font = .boldSystemFont(ofSize: 12)
        noSubscriptionsLabel.textColor = .labelColor
        textContent.addArrangedSubview(noSubscriptionsLabel)

        // Features grid (3x2)
        textContent.setCustomSpacing(10, after: noSubscriptionsLabel)
        featuresGrid = createFeaturesGrid()
        textContent.addArrangedSubview(featuresGrid)

        textContent.setContentHuggingPriority(.defaultLow, for: .horizontal)
        mainRow.addArrangedSubview(textContent)

        // Right side: button + restore
        buttonStack = NSStackView()
        buttonStack.orientation = .vertical
        buttonStack.spacing = 6
        buttonStack.alignment = .centerX

        buyButton.bezelStyle = .rounded
        buyButton.controlSize = .large
        buyButton.bezelColor = .systemBlue
        buyButton.isEnabled = false
        buyButton.target = self
        buyButton.action = #selector(buyTapped)
        buttonStack.addArrangedSubview(buyButton)

        restoreButton.title = String(localized: "settings.pro.restore_purchases", defaultValue: "Restore purchases", bundle: .macOSBridge)
        restoreButton.bezelStyle = .inline
        restoreButton.controlSize = .small
        restoreButton.isBordered = false
        restoreButton.contentTintColor = .secondaryLabelColor
        restoreButton.target = self
        restoreButton.action = #selector(restoreTapped)
        buttonStack.addArrangedSubview(restoreButton)

        mainRow.addArrangedSubview(buttonStack)

        NSLayoutConstraint.activate([
            mainRow.topAnchor.constraint(equalTo: proBox.topAnchor, constant: 14),
            mainRow.leadingAnchor.constraint(equalTo: proBox.leadingAnchor, constant: 14),
            mainRow.trailingAnchor.constraint(equalTo: proBox.trailingAnchor, constant: -14),
            mainRow.bottomAnchor.constraint(equalTo: proBox.bottomAnchor, constant: -14)
        ])

        addFullWidth(proBox)
    }

    private func createFeaturesGrid() -> NSView {
        let features = [
            String(localized: "settings.pro.feature_cameras", defaultValue: "Cameras", bundle: .macOSBridge),
            String(localized: "settings.pro.feature_groups", defaultValue: "Device groups", bundle: .macOSBridge),
            String(localized: "settings.pro.feature_deeplinks", defaultValue: "Deeplinks", bundle: .macOSBridge),
            String(localized: "settings.pro.feature_sync", defaultValue: "iCloud sync", bundle: .macOSBridge),
            String(localized: "settings.pro.feature_stream_deck", defaultValue: "Stream Deck", bundle: .macOSBridge),
            String(localized: "settings.pro.feature_webhooks", defaultValue: "Webhooks/CLI", bundle: .macOSBridge)
        ]

        let grid = NSGridView(numberOfColumns: 3, rows: 0)
        grid.rowSpacing = 4
        grid.columnSpacing = 16

        for row in stride(from: 0, to: features.count, by: 3) {
            let cells: [NSView] = (0..<3).map { col in
                let feature = features[row + col]
                let cell = NSStackView()
                cell.orientation = .horizontal
                cell.spacing = 4
                cell.alignment = .centerY

                let check = NSImageView()
                check.image = PhosphorIcon.fill("check-circle")
                check.contentTintColor = .systemGreen
                check.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
                check.translatesAutoresizingMaskIntoConstraints = false
                check.widthAnchor.constraint(equalToConstant: 14).isActive = true
                check.heightAnchor.constraint(equalToConstant: 14).isActive = true
                cell.addArrangedSubview(check)

                let label = NSTextField(labelWithString: feature)
                label.font = .systemFont(ofSize: 11)
                label.textColor = .secondaryLabelColor
                cell.addArrangedSubview(label)

                return cell
            }
            grid.addRow(with: cells)
        }

        return grid
    }

    private func loadPreferences() {
        launchSwitch.state = PreferencesManager.shared.launchAtLogin ? .on : .off
        syncSwitch.state = CloudSyncManager.shared.isSyncEnabled ? .on : .off
        updateSyncUI()
    }

    private func updateSyncUI() {
        let isPro = ProStatusCache.shared.isPro
        let syncEnabled = CloudSyncManager.shared.isSyncEnabled
        syncSwitch.isEnabled = isPro
        syncProBadge.isHidden = isPro

        let status: String
        if !isPro || !syncEnabled {
            status = syncDescription
        } else if let lastSync = CloudSyncManager.shared.lastSyncTimestamp {
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .abbreviated
            status = "Last synced \(formatter.localizedString(for: lastSync, relativeTo: Date()))."
        } else {
            status = String(localized: "settings.general.sync_enabled", defaultValue: "Sync enabled.", bundle: .macOSBridge)
        }
        syncRow.subtitleLabel?.stringValue = status
    }

    private var syncDescription: String {
        String(localized: "settings.general.sync_full_description", defaultValue: "Sync favourites, hidden items, groups, and shortcuts.", bundle: .macOSBridge)
    }

    private func updateProVisibility() {
        let isPro = ProStatusCache.shared.isPro

        proBadge.isHidden = !isPro
        thankYouLabel.isHidden = !isPro

        proSubtitleLabel.isHidden = isPro
        noSubscriptionsLabel.isHidden = isPro
        featuresGrid.isHidden = isPro
        buttonStack.isHidden = isPro
    }

    private func updateButtonTitles() {
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: NSColor.white,
            .font: NSFont.systemFont(ofSize: 14, weight: .medium)
        ]
        if let product = ProManager.shared.lifetimeProduct {
            buyButton.attributedTitle = NSAttributedString(string: "\(String(localized: "settings.pro.get_pro", defaultValue: "Get Pro", bundle: .macOSBridge)) \u{2013} \(product.displayPrice)", attributes: attrs)
            buyButton.isEnabled = true
        } else {
            buyButton.attributedTitle = NSAttributedString(string: String(localized: "settings.pro.get_pro", defaultValue: "Get Pro", bundle: .macOSBridge), attributes: attrs)
            buyButton.isEnabled = false
        }
    }

    private func setupBindings() {
        ProManager.shared.$isPro
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateProVisibility()
                self?.updateSyncUI()
            }
            .store(in: &cancellables)

        ProManager.shared.$products
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateButtonTitles() }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: CloudSyncManager.syncStatusChangedNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateSyncUI() }
            .store(in: &cancellables)
    }

    @objc private func launchSwitchChanged(_ sender: NSSwitch) {
        PreferencesManager.shared.launchAtLogin = sender.state == .on
    }

    @objc private func syncSwitchChanged(_ sender: NSSwitch) {
        CloudSyncManager.shared.isSyncEnabled = sender.state == .on
        updateSyncUI()
    }

    @objc private func buyTapped() {
        guard let product = ProManager.shared.lifetimeProduct else { return }
        Task {
            do { _ = try await ProManager.shared.purchase(product) }
            catch { print("Purchase error: \(error)") }
        }
    }

    @objc private func restoreTapped() {
        Task { await ProManager.shared.restore() }
    }
}

// MARK: - Platform card button

class PlatformCardButton: NSView {

    var onSelect: (() -> Void)?
    var isSelected: Bool {
        didSet { needsDisplay = true }
    }

    private let iconView = NSImageView()
    private let titleLabel: NSTextField
    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    init(icon: NSImage?, title: String, isSelected: Bool) {
        self.isSelected = isSelected
        self.titleLabel = NSTextField(labelWithString: title)
        super.init(frame: .zero)

        // Icon
        iconView.image = icon
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        // Title
        titleLabel.font = .systemFont(ofSize: 10, weight: .medium)
        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 95),
            heightAnchor.constraint(equalToConstant: 68),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -6),
            iconView.widthAnchor.constraint(equalToConstant: 28),
            iconView.heightAnchor.constraint(equalToConstant: 28),
            titleLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 4),
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea!)
    }

    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        let bgColor: NSColor
        if isHovered && !isSelected {
            bgColor = isDark ? NSColor(white: 0.22, alpha: 1.0) : NSColor(white: 0.85, alpha: 1.0)
        } else {
            bgColor = isDark ? NSColor(white: 0.18, alpha: 1.0) : NSColor(white: 0.90, alpha: 1.0)
        }

        bgColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()

        if isSelected {
            NSColor.controlAccentColor.setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 7, yRadius: 7)
            ring.lineWidth = 2
            ring.stroke()
        }
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        if !isSelected {
            NSCursor.pointingHand.set()
        }
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        NSCursor.arrow.set()
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if !isSelected {
            alphaValue = 0.7
        }
    }

    override func mouseUp(with event: NSEvent) {
        alphaValue = 1.0
        let location = convert(event.locationInWindow, from: nil)
        if bounds.contains(location) && !isSelected {
            onSelect?()
        }
    }
}
