//
//  MacSensorKind.swift
//  macOSBridge
//
//  Mac sensor definitions, HomeKit reserved AIDs, Home Assistant entity metadata,
//  OS availability checks, and microphone exclusion matching.
//

import Foundation

enum MacSensorKind: String, CaseIterable, Codable, Equatable, Hashable {
    case microphone
    case camera
    case active

    /// Reserved HAP accessory IDs far above user virtual devices (which start at 2).
    /// Each sensor has its own stable AID so toggling one never disturbs HomeKit
    /// automations referencing the others.
    static let reservedAIDRange: ClosedRange<UInt64> = 10_000...10_099

    var hapAID: UInt64 {
        switch self {
        case .microphone: return 10_001
        case .camera: return 10_002
        case .active: return 10_003
        }
    }

    /// Home Assistant mobile_app sensor unique_id (distinct from HA Companion app).
    var haUniqueId: String {
        switch self {
        case .microphone: return "itsyhome_audio_input_in_use"
        case .camera: return "itsyhome_camera_in_use"
        case .active: return "itsyhome_active"
        }
    }

    /// Home Assistant sensor friendly name – matches Companion app naming.
    var haName: String {
        switch self {
        case .microphone: return "Audio Input In Use"
        case .camera: return "Camera In Use"
        case .active: return "Active"
        }
    }

    var haIcon: String {
        switch self {
        case .microphone: return "mdi:microphone"
        case .camera: return "mdi:camera"
        case .active: return "mdi:laptop"
        }
    }

    /// Accessory name published to Apple Home (e.g. "MacBook Air Microphone").
    func homeKitAccessoryName(macName: String) -> String {
        switch self {
        case .microphone:
            return String(localized: "mac_sensors.hk_name.microphone", defaultValue: "\(macName) Microphone", bundle: .macOSBridge)
        case .camera:
            return String(localized: "mac_sensors.hk_name.camera", defaultValue: "\(macName) Camera", bundle: .macOSBridge)
        case .active:
            return String(localized: "mac_sensors.hk_name.active", defaultValue: "\(macName) Active", bundle: .macOSBridge)
        }
    }

    /// Settings title for this sensor.
    var displayName: String {
        switch self {
        case .microphone:
            return String(localized: "mac_sensors.microphone.title", defaultValue: "Microphone in use", bundle: .macOSBridge)
        case .camera:
            return String(localized: "mac_sensors.camera.title", defaultValue: "Camera in use", bundle: .macOSBridge)
        case .active:
            return String(localized: "mac_sensors.active.title", defaultValue: "Mac in use", bundle: .macOSBridge)
        }
    }

    /// Short description shown under the title in Settings: when the sensor is
    /// on, worded so that it can't be read as its current state.
    var subtitle: String {
        switch self {
        case .microphone:
            return String(localized: "mac_sensors.microphone.subtitle", defaultValue: "On while another app uses a microphone.", bundle: .macOSBridge)
        case .camera:
            return String(localized: "mac_sensors.camera.subtitle", defaultValue: "On while another app uses a camera.", bundle: .macOSBridge)
        case .active:
            return String(localized: "mac_sensors.active.subtitle", defaultValue: "On while the Mac is unlocked, the display is on and you're using it.", bundle: .macOSBridge)
        }
    }

    /// Live state word shown in Settings, the same for every sensor.
    static func stateWord(isInUse: Bool) -> String {
        isInUse
            ? String(localized: "mac_sensors.state.in_use", defaultValue: "In use", bundle: .macOSBridge)
            : String(localized: "mac_sensors.state.not_in_use", defaultValue: "Not in use", bundle: .macOSBridge)
    }

    /// Microphone sensor requires macOS 14.2+ (14.0–14.1 lacks process-level audio input API).
    static func isSupported(_ kind: MacSensorKind, osVersion: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> Bool {
        switch kind {
        case .microphone:
            return osVersion.majorVersion > 14 || (osVersion.majorVersion == 14 && osVersion.minorVersion >= 2)
        case .camera, .active:
            return osVersion.majorVersion >= 14
        }
    }

    var isSupportedOnCurrentOS: Bool {
        Self.isSupported(self)
    }
}

// MARK: - Microphone exclusions

/// Represents an audio client process currently capturing from a microphone.
struct AudioInputProcessInfo: Equatable {
    let pid: pid_t
    let bundleId: String
    let appName: String
    let inputDeviceNames: [String]
}

enum MacSensorExclusionMatcher {

    /// Default excluded apps and virtual audio devices that keep the mic open continuously.
    static let defaultExclusions: [String] = [
        "Krisp",
        "Wispr Flow",
        "macOS Dictation",
        "BlackHole",
        "Loopback"
    ]

    /// Known bundle ID aliases for friendly default exclusion names.
    private static let knownAliases: [String: [String]] = [
        "krisp": ["ai.krisp.krispmac", "ai.krisp"],
        "wispr flow": ["com.electron.wispr-flow", "com.wispr.flow", "wispr"],
        "macos dictation": [
            "com.apple.speechrecognitioncore.speechrecognitiond",
            "com.apple.corespeechd",
            "com.apple.corespeechd_system",
            "com.apple.corespeech",
            "com.apple.siri"
        ],
        "blackhole": ["blackhole"],
        "loopback": ["com.rogueamoeba.loopback", "loopback"]
    ]

    /// System daemons used when HomeKit bidirectional camera talk-back runs out-of-process.
    private static let talkBackDaemonBundleIds: Set<String> = [
        "com.apple.avconferenced",
        "com.apple.homed",
        "com.apple.mediaserverd",
        "com.apple.coreaudio"
    ]

    /// Own process / bundle IDs that are always ignored.
    private static let ownBundleIds: Set<String> = [
        "com.nickustinov.itsyhome",
        "com.nickustinov.itsyhome.macosbridge"
    ]

    /// Returns whether a capturing process should be ignored.
    static func isExcluded(
        _ process: AudioInputProcessInfo,
        userExclusions: [String],
        ownPID: pid_t = ProcessInfo.processInfo.processIdentifier,
        isTalkingInItsyhome: Bool = false
    ) -> Bool {
        if process.pid == ownPID {
            return true
        }

        let bid = process.bundleId.lowercased()
        let app = process.appName.lowercased()
        let devices = process.inputDeviceNames.map { $0.lowercased() }

        if !bid.isEmpty && ownBundleIds.contains(bid) {
            return true
        }

        if isTalkingInItsyhome && !bid.isEmpty && talkBackDaemonBundleIds.contains(bid) {
            return true
        }

        for rawEntry in userExclusions {
            let entry = rawEntry.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !entry.isEmpty else { continue }

            // Direct match against bundle ID, app name, or input device name.
            if (!bid.isEmpty && (bid == entry || bid.hasPrefix(entry + ".") || bid.contains(entry))) ||
               (!app.isEmpty && app.contains(entry)) ||
               devices.contains(where: { $0.contains(entry) }) {
                return true
            }

            // Friendly name alias lookup (e.g. "macOS Dictation" -> corespeechd).
            if let aliases = knownAliases[entry] {
                for alias in aliases {
                    if (!bid.isEmpty && (bid == alias || bid.hasPrefix(alias + ".") || bid.contains(alias))) ||
                       (!app.isEmpty && app.contains(alias)) ||
                       devices.contains(where: { $0.contains(alias) }) {
                        return true
                    }
                }
            }
        }

        return false
    }
}
