//
//  PreferencesManager+Names.swift
//  macOSBridge
//
//  The user's own names for devices and cameras (per-home)
//

import Foundation

extension PreferencesManager {

    var customNames: [String: String] {
        CustomNames.stored(homeId: currentHomeId, in: defaults)
    }

    func customName(for itemId: String) -> String? {
        customNames[itemId]
    }

    /// Nil or a blank name goes back to the real one.
    func setCustomName(_ name: String?, for itemId: String) {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var names = customNames
        names[itemId] = trimmed.isEmpty ? nil : trimmed
        guard let data = try? JSONEncoder().encode(names) else { return }
        defaults.set(data, forKey: homeKey(CustomNames.key))
        postNotification()
    }
}
