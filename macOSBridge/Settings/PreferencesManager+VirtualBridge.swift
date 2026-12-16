//
//  PreferencesManager+VirtualBridge.swift
//  macOSBridge
//
//  Settings for sharing sensors with the home: the switch, and the persisted
//  HomeKit setup code shown to the user for pairing.
//
import Foundation

extension PreferencesManager {
    /// Named after the HomeKit bridge, which is all it turned on before 4.0.0.
    private static let sensorSharingEnabledKey = "virtualBridgeEnabled"
    private static let virtualBridgeSetupCodeKey = "virtualBridgeSetupCode"

    /// The switch on Settings → Sensors, for everything this Mac shares: the
    /// Mac's own sensors, and virtual sensors in Apple Home.
    var sensorSharingEnabled: Bool {
        get { defaults.bool(forKey: Self.sensorSharingEnabledKey) }
        set { defaults.set(newValue, forKey: Self.sensorSharingEnabledKey); postNotification() }
    }

    /// Stable HomeKit setup code in XXX-XX-XXX form, generated once and persisted.
    var virtualBridgeSetupCode: String {
        if let existing = defaults.string(forKey: Self.virtualBridgeSetupCodeKey), !existing.isEmpty {
            return existing
        }
        let digits = (0..<8).map { _ in String(Int.random(in: 0...9)) }.joined()
        let code = "\(digits.prefix(3))-\(digits.dropFirst(3).prefix(2))-\(digits.suffix(3))"
        defaults.set(code, forKey: Self.virtualBridgeSetupCodeKey)
        return code
    }

    /// Clear the stored setup code so a fresh one is generated on next access
    /// (used by the bridge's full reset).
    func resetVirtualBridgeSetupCode() {
        defaults.removeObject(forKey: Self.virtualBridgeSetupCodeKey)
        postNotification()
    }
}
