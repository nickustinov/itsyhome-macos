//
//  AboutSection.swift
//  macOSBridge
//
//  About section
//

import AppKit

class AboutSection: SettingsPane {

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupContent() {
        addFullWidth(createIntroCard())
        addCard([
            linkRow(String(localized: "settings.about.website", defaultValue: "Website", bundle: .macOSBridge), link: "itsyhome.app"),
            linkRow(String(localized: "settings.about.github", defaultValue: "GitHub", bundle: .macOSBridge), link: "github.com/nickustinov/itsyhome-macos")
        ])
    }

    /// App icon, name and version, centred as at the top of System Settings → General.
    private func createIntroCard() -> NSView {
        let iconView = NSImageView()
        iconView.image = NSApp.applicationIconImage
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 72).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 72).isActive = true

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"

        let descLabel = NSTextField(wrappingLabelWithString: String(localized: "settings.about.description", defaultValue: "A lightweight smart home controller for your menu bar", bundle: .macOSBridge))
        descLabel.isSelectable = false
        descLabel.font = .systemFont(ofSize: 13)
        descLabel.textColor = .secondaryLabelColor
        descLabel.alignment = .center

        let nameLabel = createLabel("Itsyhome", style: .title)
        let stack = NSStackView(views: [
            iconView,
            nameLabel,
            createLabel("Version \(version) (\(build))", style: .subtitle),
            descLabel
        ])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 4
        stack.setCustomSpacing(12, after: iconView)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let card = CardBoxView()
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -20),
            stack.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: card.widthAnchor, constant: -40)
        ])
        return card
    }

    private func linkRow(_ title: String, link: String) -> SettingsRow {
        let button = LinkButton(title: link, url: URL(string: "https://\(link)")!)
        return SettingsRow(title: title, control: button)
    }
}
