//
//  PreferencesManager+MacSensors.swift
//  macOSBridge
//
//  Persisted settings for Mac sensors (all sensors off by default).
//

import Foundation

extension PreferencesManager {

    private static let macSensorsConsentKey = "macSensorsConsentGiven"
    private static let macSensorMicrophoneKey = "macSensorMicrophoneEnabled"
    private static let macSensorCameraKey = "macSensorCameraEnabled"
    private static let macSensorActiveKey = "macSensorActiveEnabled"
    private static let macSensorIdleMinutesKey = "macSensorIdleMinutes"
    private static let macSensorExcludedAppsKey = "macSensorExcludedApps"

    static let defaultMacSensorIdleMinutes = 5
    static let macSensorIdleMinuteOptions: [Int] = [1, 2, 5, 10, 15, 30, 60]

    var macSensorsConsentGiven: Bool {
        get { defaults.bool(forKey: Self.macSensorsConsentKey) }
        set { defaults.set(newValue, forKey: Self.macSensorsConsentKey) }
    }

    var macSensorMicrophoneEnabled: Bool {
        get { defaults.bool(forKey: Self.macSensorMicrophoneKey) }
        set { defaults.set(newValue, forKey: Self.macSensorMicrophoneKey); postNotification() }
    }

    var macSensorCameraEnabled: Bool {
        get { defaults.bool(forKey: Self.macSensorCameraKey) }
        set { defaults.set(newValue, forKey: Self.macSensorCameraKey); postNotification() }
    }

    var macSensorActiveEnabled: Bool {
        get { defaults.bool(forKey: Self.macSensorActiveKey) }
        set { defaults.set(newValue, forKey: Self.macSensorActiveKey); postNotification() }
    }

    var macSensorIdleMinutes: Int {
        get {
            let stored = defaults.integer(forKey: Self.macSensorIdleMinutesKey)
            return stored > 0 ? stored : Self.defaultMacSensorIdleMinutes
        }
        set {
            defaults.set(max(1, newValue), forKey: Self.macSensorIdleMinutesKey)
            postNotification()
        }
    }

    var macSensorExcludedApps: [String] {
        get {
            if let stored = defaults.stringArray(forKey: Self.macSensorExcludedAppsKey) {
                return stored
            }
            return MacSensorExclusionMatcher.defaultExclusions
        }
        set {
            defaults.set(newValue, forKey: Self.macSensorExcludedAppsKey)
            postNotification()
        }
    }

    /// The sensors the user picked, whether or not sharing is on.
    var chosenMacSensors: Set<MacSensorKind> {
        var result: Set<MacSensorKind> = []
        if macSensorMicrophoneEnabled && MacSensorKind.microphone.isSupportedOnCurrentOS {
            result.insert(.microphone)
        }
        if macSensorCameraEnabled { result.insert(.camera) }
        if macSensorActiveEnabled { result.insert(.active) }
        return result
    }

    /// The sensors to watch.
    var enabledMacSensors: Set<MacSensorKind> {
        sensorSharingEnabled ? chosenMacSensors : []
    }

    var anyMacSensorEnabled: Bool {
        !enabledMacSensors.isEmpty
    }

    func setMacSensorChosen(_ kind: MacSensorKind, _ chosen: Bool) {
        switch kind {
        case .microphone: macSensorMicrophoneEnabled = chosen
        case .camera: macSensorCameraEnabled = chosen
        case .active: macSensorActiveEnabled = chosen
        }
    }

    func resetMacSensorExcludedApps() {
        defaults.removeObject(forKey: Self.macSensorExcludedAppsKey)
        postNotification()
    }
}
