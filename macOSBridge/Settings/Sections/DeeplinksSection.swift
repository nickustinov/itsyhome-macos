//
//  DeeplinksSection.swift
//  macOSBridge
//
//  Deeplinks documentation section
//

import AppKit

class DeeplinksSection: SettingsPane {

    private let actions: [(action: String, example: String)] = [
        ("Toggle", "toggle/Office/Spotlights"),
        ("Turn on", "on/Kitchen/Light"),
        ("Turn off", "off/Bedroom/Lamp"),
        ("Brightness", "brightness/50/Office/Lamp"),
        ("Position", "position/75/Living%20Room/Blinds"),
        ("Temperature", "temp/22/Hallway/Thermostat"),
        ("Color", "color/120/100/Bedroom/Light"),
        ("Scene", "scene/Goodnight"),
        ("Lock", "lock/Front%20Door"),
        ("Unlock", "unlock/Front%20Door"),
        ("Open", "open/Garage/Door"),
        ("Close", "close/Bedroom/Blinds")
    ]

    private let targetFormats: [(format: String, description: String)] = [
        ("Room/Device", String(localized: "settings.deeplinks.device_in_room", defaultValue: "Device in specific room", bundle: .macOSBridge)),
        ("Room/group.Name", String(localized: "settings.deeplinks.group_in_room", defaultValue: "Group scoped to a room", bundle: .macOSBridge)),
        ("group.Name", String(localized: "settings.deeplinks.global_group", defaultValue: "Global group (all rooms)", bundle: .macOSBridge))
    ]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupContent() {
        addProBannerIfNeeded()

        addCard([
            SettingsRow(
                icon: SettingsIconTile(section: .deeplinks, size: 26),
                title: SettingsSection.deeplinks.title,
                subtitle: "Control your HomeKit devices from Shortcuts, Alfred, Raycast, Stream Deck, and other automation tools using URL schemes."
            ),
            SettingsRow(
                title: String(localized: "settings.deeplinks.url_format", defaultValue: "URL format", bundle: .macOSBridge),
                control: SettingsRow.valueLabel("itsyhome://<action>/<target>", monospaced: true)
            )
        ])

        addHeader(
            String(localized: "settings.deeplinks.actions", defaultValue: "Actions (examples)", bundle: .macOSBridge),
            note: "Tip: Use %20 for spaces in room or device names."
        )
        addCard(actions.map { exampleRow($0.action, example: CopyableExample(text: "itsyhome://\($0.example)")) })

        addHeader(String(localized: "settings.deeplinks.target_formats", defaultValue: "Target formats", bundle: .macOSBridge))
        addCard(targetFormats.map {
            SettingsRow(title: $0.description, control: SettingsRow.valueLabel($0.format, monospaced: true))
        })
    }
}
