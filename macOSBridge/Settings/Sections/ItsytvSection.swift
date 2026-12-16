//
//  ItsytvSection.swift
//  macOSBridge
//
//  Companion app promotion panel for Itsytv
//

import AppKit

class ItsytvSection: SettingsPane {

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupContent() {
        // Main card with image on left, text on right
        let cardBox = CardBoxView()

        // Horizontal layout: image | text
        let hStack = NSStackView()
        hStack.orientation = .horizontal
        hStack.spacing = 20
        hStack.alignment = .top
        hStack.translatesAutoresizingMaskIntoConstraints = false
        cardBox.addSubview(hStack)

        NSLayoutConstraint.activate([
            hStack.topAnchor.constraint(equalTo: cardBox.topAnchor, constant: 16),
            hStack.leadingAnchor.constraint(equalTo: cardBox.leadingAnchor, constant: 16),
            hStack.trailingAnchor.constraint(equalTo: cardBox.trailingAnchor, constant: -16),
            hStack.bottomAnchor.constraint(equalTo: cardBox.bottomAnchor, constant: -16)
        ])

        // Remote image (452x1600 @2x = 226x800pt logical)
        let imageView = NSImageView()
        imageView.image = Bundle(for: ItsytvSection.self).image(forResource: "itsytv-remote")
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = 6
        imageView.layer?.masksToBounds = true
        hStack.addArrangedSubview(imageView)

        let imageAspectRatio: CGFloat = 1600.0 / 452.0
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: 120),
            imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor, multiplier: imageAspectRatio)
        ])

        // Text content on the right
        let textStack = NSStackView()
        textStack.orientation = .vertical
        textStack.spacing = 8
        textStack.alignment = .leading
        hStack.addArrangedSubview(textStack)

        let titleLabel = createLabel("Itsytv", style: .sectionHeader)
        textStack.addArrangedSubview(titleLabel)

        let descLabel = NSTextField(wrappingLabelWithString: String(localized: "settings.itsytv.description", defaultValue: "A companion app for controlling Apple TV from your Mac menu bar, iPhone or iPad. Full remote control, now playing, app launcher and keyboard shortcuts.", bundle: .macOSBridge))
        descLabel.font = .systemFont(ofSize: 13)
        descLabel.textColor = .secondaryLabelColor
        textStack.addArrangedSubview(descLabel)

        // Features list
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.heightAnchor.constraint(equalToConstant: 2).isActive = true
        textStack.addArrangedSubview(spacer)

        let features = [
            String(localized: "settings.itsytv.feature_remote", defaultValue: "Full remote with D-pad and playback controls", bundle: .macOSBridge),
            String(localized: "settings.itsytv.feature_now_playing", defaultValue: "Now playing with live progress tracking", bundle: .macOSBridge),
            String(localized: "settings.itsytv.feature_apps", defaultValue: "Browse and launch Apple TV apps", bundle: .macOSBridge),
            String(localized: "settings.itsytv.feature_keyboard", defaultValue: "Keyboard shortcuts for quick control", bundle: .macOSBridge),
            String(localized: "settings.itsytv.feature_multiple", defaultValue: "Works with multiple Apple TVs", bundle: .macOSBridge)
        ]

        for feature in features {
            let row = NSStackView()
            row.orientation = .horizontal
            row.spacing = 6
            row.alignment = .firstBaseline

            let bullet = NSTextField(labelWithString: "\u{2022}")
            bullet.font = .systemFont(ofSize: 13)
            bullet.textColor = .secondaryLabelColor
            bullet.setContentHuggingPriority(.required, for: .horizontal)
            row.addArrangedSubview(bullet)

            let label = NSTextField(wrappingLabelWithString: feature)
            label.font = .systemFont(ofSize: 13)
            label.textColor = .secondaryLabelColor
            row.addArrangedSubview(label)

            textStack.addArrangedSubview(row)
        }

        // App Store button, with the free Mac version as the second option
        let buttonSpacer = NSView()
        buttonSpacer.translatesAutoresizingMaskIntoConstraints = false
        buttonSpacer.heightAnchor.constraint(equalToConstant: 4).isActive = true
        textStack.addArrangedSubview(buttonSpacer)

        let appStoreButton = NSButton(title: String(localized: "settings.itsytv.app_store", defaultValue: "View on the App Store", bundle: .macOSBridge), target: self, action: #selector(openAppStore))
        appStoreButton.bezelStyle = .rounded
        appStoreButton.controlSize = .regular
        appStoreButton.bezelColor = .controlAccentColor
        textStack.addArrangedSubview(appStoreButton)
        textStack.addArrangedSubview(createLabel(String(localized: "settings.itsytv.one_purchase", defaultValue: "One purchase for Mac, iPhone and iPad", bundle: .macOSBridge), style: .caption))

        textStack.addArrangedSubview(LinkButton(
            title: String(localized: "settings.itsytv.free_mac", defaultValue: "Mac only: free and open source on GitHub", bundle: .macOSBridge),
            url: URL(string: "https://github.com/nickustinov/itsytv-macos")!,
            fontSize: 11
        ))

        addFullWidth(cardBox)
    }

    @objc private func openAppStore() {
        if let url = URL(string: "https://apps.apple.com/app/itsytv/id6759216148") {
            NSWorkspace.shared.open(url)
        }
    }
}
