//
//  HomeKitPairingPanel.swift
//  macOSBridge
//
//  Sheet for adding this Mac's sensors to Apple Home: a QR code to scan, or the
//  setup code to type. Closes by itself once paired.
//

import AppKit

final class HomeKitPairingPanel: SettingsPane {

    private static let width: CGFloat = 400
    private static let codeSize: CGFloat = 150

    private let codeView = NSImageView()
    private let setupCode = CopyableExample(text: "")

    private var title: String {
        String(localized: "settings.homekit_bridge.instructions.title", defaultValue: "Add to Apple Home", bundle: .macOSBridge)
    }

    static var resetTitle: String {
        String(localized: "settings.homekit_bridge.reset_pairing_button", defaultValue: "Reset pairing", bundle: .macOSBridge)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
        update()
        NotificationCenter.default.addObserver(self, selector: #selector(bridgeChanged), name: VirtualBridgeService.statusChangedNotification, object: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    func makeSheet() -> NSWindow {
        makeSheet(title: title, width: Self.width)
    }

    // MARK: - Layout

    private func setupContent() {
        addSheetTitle(title)
        addCodeCard()

        let steps = [
            String(localized: "settings.sensors.pairing.step1", defaultValue: "In the Home app, choose Add Accessory, then More options.", bundle: .macOSBridge),
            String(localized: "settings.sensors.pairing.step2", defaultValue: "Pick “\(VirtualBridgeService.bridgeDisplayName)” and enter the setup code.", bundle: .macOSBridge),
            String(localized: "settings.sensors.pairing.step3", defaultValue: "Choose a room for each sensor.", bundle: .macOSBridge)
        ]
        addCard([
            SettingsRow(title: String(localized: "settings.homekit_bridge.setup_code_label", defaultValue: "Setup code", bundle: .macOSBridge), control: setupCode)
        ] + steps.enumerated().map { SettingsRow(title: "\($0.offset + 1). \($0.element)") })

        let done = button(String(localized: "common.done", defaultValue: "Done", bundle: .macOSBridge), action: #selector(doneTapped))
        done.keyEquivalent = "\r"
        addLeadingButton(button(Self.resetTitle, action: #selector(resetTapped)), to: addButtons([done]))
    }

    /// The code is always black on white, so cameras read it in dark mode too.
    private func addCodeCard() {
        let paper = NSView()
        paper.wantsLayer = true
        paper.layer?.backgroundColor = .white
        paper.layer?.cornerRadius = 8
        let hint = NSTextField(wrappingLabelWithString: String(localized: "settings.homekit_bridge.instructions.scan_hint", defaultValue: "Scan with the iPhone camera or the Home app, or add manually:", bundle: .macOSBridge))
        hint.isSelectable = false
        hint.alignment = .center
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.preferredMaxLayoutWidth = Self.width - 2 * SettingsStyle.paneInset - 2 * SettingsStyle.cardPadding

        let card = CardBoxView()
        for view in [paper, hint] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(view)
        }
        codeView.translatesAutoresizingMaskIntoConstraints = false
        paper.addSubview(codeView)
        NSLayoutConstraint.activate([
            codeView.widthAnchor.constraint(equalToConstant: Self.codeSize),
            codeView.heightAnchor.constraint(equalToConstant: Self.codeSize),
            codeView.topAnchor.constraint(equalTo: paper.topAnchor, constant: 4),
            codeView.leadingAnchor.constraint(equalTo: paper.leadingAnchor, constant: 4),
            codeView.trailingAnchor.constraint(equalTo: paper.trailingAnchor, constant: -4),
            codeView.bottomAnchor.constraint(equalTo: paper.bottomAnchor, constant: -4),

            paper.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            paper.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            hint.topAnchor.constraint(equalTo: paper.bottomAnchor, constant: 10),
            hint.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: SettingsStyle.cardPadding),
            hint.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -SettingsStyle.cardPadding),
            hint.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12)
        ])
        addFullWidth(card)
    }

    private func update() {
        let code = PreferencesManager.shared.virtualBridgeSetupCode
        setupCode.text = code
        codeView.image = HAPSetupQRCode.setupURI(setupCode: code, setupID: VirtualBridgeService.setupID)
            .flatMap { HAPSetupQRCode.qrImage(uri: $0, size: Self.codeSize) }
    }

    // MARK: - Actions

    @objc private func bridgeChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.update()
            if VirtualBridgeService.shared.isPaired {
                self?.closeSheet(.OK)
            }
        }
    }

    @objc private func doneTapped() {
        closeSheet(.OK)
    }

    @objc private func resetTapped() {
        Self.confirmReset(over: window)
    }

    static func confirmReset(over window: NSWindow?) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "settings.homekit_bridge.reset_alert.title", defaultValue: "Reset HomeKit pairing?", bundle: .macOSBridge)
        alert.informativeText = String(localized: "settings.homekit_bridge.reset_alert.message_named", defaultValue: "This unpairs the bridge and generates a new setup code. Remove \"\(VirtualBridgeService.bridgeDisplayName)\" from the Apple Home app, then add it again with the new code.", bundle: .macOSBridge)
        alert.addButton(withTitle: String(localized: "settings.homekit_bridge.reset_alert.confirm_button", defaultValue: "Reset", bundle: .macOSBridge)).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "settings.homekit_bridge.reset_alert.cancel_button", defaultValue: "Cancel", bundle: .macOSBridge))
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            Task { await VirtualBridgeService.shared.resetPairing() }
        }
    }
}
