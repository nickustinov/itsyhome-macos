//
//  SettingsSection.swift
//  macOSBridge
//
//  The sections of the settings window, as listed in its sidebar
//

import AppKit

enum SettingsSection: CaseIterable {
    case general
    case homeAssistant
    case networks
    case accessories
    case menu
    case cameras
    case homeAutomations
    case sensors
    case deeplinks
    case webhooks
    case itsyhomeIOS
    case itsytv
    case about

    var title: String {
        switch self {
        case .general: return String(localized: "settings.general.title", defaultValue: "General", bundle: .macOSBridge)
        case .homeAssistant: return String(localized: "settings.home_assistant.title", defaultValue: "Home Assistant", bundle: .macOSBridge)
        case .accessories: return String(localized: "settings.home.title", defaultValue: "Home", bundle: .macOSBridge)
        case .cameras: return String(localized: "settings.cameras.title", defaultValue: "Cameras", bundle: .macOSBridge)
        case .networks: return String(localized: "settings.networks.title", defaultValue: "Networks", bundle: .macOSBridge)
        case .menu: return String(localized: "settings.menu.title", defaultValue: "Menu", bundle: .macOSBridge)
        case .deeplinks: return String(localized: "settings.deeplinks.title", defaultValue: "Deeplinks", bundle: .macOSBridge)
        case .webhooks: return String(localized: "settings.webhooks.title", defaultValue: "Webhooks/CLI", bundle: .macOSBridge)
        case .homeAutomations: return String(localized: "home_automations.title", defaultValue: "Automations", bundle: .macOSBridge)
        case .sensors: return String(localized: "settings.sensors.title", defaultValue: "Sensors", bundle: .macOSBridge)
        case .itsyhomeIOS: return String(localized: "settings.itsyhome_ios.section_title", defaultValue: "Itsyhome for iOS", bundle: .macOSBridge)
        case .itsytv: return String(localized: "settings.itsytv.title", defaultValue: "Apple TV remote", bundle: .macOSBridge)
        case .about: return String(localized: "settings.about.title", defaultValue: "About", bundle: .macOSBridge)
        }
    }

    var tileIcon: NSImage? {
        guard let phosphorIcon else {
            return Bundle.macOSBridge.image(forResource: "ItsytvIcon")
        }
        switch self {
        case .networks, .deeplinks: return PhosphorIcon.regular(phosphorIcon) // only recognisable as lines
        default: return PhosphorIcon.fill(phosphorIcon)
        }
    }

    /// Nil for Itsytv, which has its own menu bar icon.
    var phosphorIcon: String? {
        switch self {
        case .general: return "gear"
        case .homeAssistant: return "plug"
        case .accessories: return "house"
        case .cameras: return "security-camera"
        case .networks: return "wifi-high"
        case .menu: return "sliders-horizontal"
        case .deeplinks: return "link"
        case .webhooks: return "globe"
        case .homeAutomations: return "lightning"
        case .sensors: return "broadcast"
        case .itsyhomeIOS: return "device-mobile"
        case .itsytv: return nil
        case .about: return "info"
        }
    }

    var tileColor: NSColor {
        switch self {
        case .general, .menu, .about: return .systemGray
        case .homeAssistant: return .systemCyan
        case .accessories: return .systemOrange
        case .cameras: return .systemGreen
        case .networks, .itsyhomeIOS: return .systemBlue
        case .deeplinks: return .systemIndigo
        case .webhooks, .itsytv: return .black
        case .homeAutomations: return .systemRed
        case .sensors: return .systemPurple
        }
    }

    var isProFeature: Bool {
        switch self {
        case .cameras, .networks, .deeplinks, .webhooks, .itsyhomeIOS, .homeAutomations, .sensors: return true
        default: return false
        }
    }

    private func isAvailable(on platform: SelectedPlatform) -> Bool {
        switch self {
        case .homeAssistant:
            return platform == .homeAssistant
        case .homeAutomations:
            return platform != .homeAssistant // which has its own editor
        default:
            return true
        }
    }

    /// The sidebar's groups, with the sections this platform has: setup, what
    /// you see, integrations, and Itsyhome's other apps.
    static func groups(for platform: SelectedPlatform) -> [[SettingsSection]] {
        let groups: [[SettingsSection]] = [
            [.general, .homeAssistant, .networks],
            [.accessories, .menu, .cameras],
            [.homeAutomations, .sensors, .deeplinks, .webhooks],
            [.itsyhomeIOS, .itsytv, .about]
        ]
        return groups.map { $0.filter { $0.isAvailable(on: platform) } }
    }
}
