//
//  AutomationSceneRegistry.swift
//  Itsyhome
//
//  Knows the scenes that only hold an automation's actions, so that they
//  aren't listed among the user's scenes
//

import Foundation

/// HomeKit gives a scene another id on every device, so other devices know it
/// by its name. The iPhone app keeps the same list under the same keys.
final class AutomationSceneRegistry {

    static let shared = AutomationSceneRegistry()

    private static let localKey = "automationOwnedActionSetIds"
    private static let cloudKey = "automationSceneNames"

    private let defaults: UserDefaults
    private let cloud: CloudKeyValueStore

    init(defaults: UserDefaults = .standard, cloud: CloudKeyValueStore = NSUbiquitousKeyValueStore.default) {
        self.defaults = defaults
        self.cloud = cloud
    }

    private var ids: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.localKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Self.localKey) }
    }

    private var names: Set<String> {
        get { Set(cloud.object(forKey: Self.cloudKey) as? [String] ?? []) }
        set { cloud.set(newValue.sorted(), forKey: Self.cloudKey) }
    }

    private func cloudName(_ name: String, _ home: String) -> String {
        home + "\u{1F}" + name
    }

    func register(id: String, name: String, home: String) {
        ids.insert(id)
        names.insert(cloudName(name, home))
    }

    func unregister(id: String, name: String, home: String) {
        ids.remove(id)
        names.remove(cloudName(name, home))
    }

    func isRegistered(id: String, name: String, home: String) -> Bool {
        ids.contains(id) || names.contains(cloudName(name, home))
    }

    /// Tells the other devices about scenes this one made before they shared
    /// the list, or that were renamed since.
    func share(_ scenes: [(id: String, name: String)], home: String) {
        let known = names
        let missing = scenes.filter { ids.contains($0.id) }.map { cloudName($0.name, home) }.filter { !known.contains($0) }
        if !missing.isEmpty {
            names = known.union(missing)
        }
    }
}
