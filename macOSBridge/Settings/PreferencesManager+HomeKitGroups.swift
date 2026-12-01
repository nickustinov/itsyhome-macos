//
//  PreferencesManager+HomeKitGroups.swift
//  macOSBridge
//
//  How Itsyhome shows the groups made in the Home app (per-home)
//

import Foundation

extension PreferencesManager {

    private static let hiddenHomeKitGroupIdsKey = "hiddenHomeKitGroupIds"
    private static let homeKitGroupOptionsKey = "homeKitGroupOptions"

    var hiddenHomeKitGroupIds: Set<String> {
        get { Set(defaults.stringArray(forKey: homeKey(Self.hiddenHomeKitGroupIdsKey)) ?? []) }
        set {
            defaults.set(Array(newValue), forKey: homeKey(Self.hiddenHomeKitGroupIdsKey))
            postNotification()
        }
    }

    func toggleHomeKitGroupHidden(id: String) {
        var ids = hiddenHomeKitGroupIds
        if ids.remove(id) == nil {
            ids.insert(id)
        }
        hiddenHomeKitGroupIds = ids
    }

    private var homeKitGroupOptions: [String: HomeKitGroups.Options] {
        get {
            guard let data = defaults.data(forKey: homeKey(Self.homeKitGroupOptionsKey)) else { return [:] }
            return (try? JSONDecoder().decode([String: HomeKitGroups.Options].self, from: data)) ?? [:]
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: homeKey(Self.homeKitGroupOptionsKey))
            postNotification()
        }
    }

    func setHomeKitGroupOptions(_ options: HomeKitGroups.Options, for groupId: String) {
        homeKitGroupOptions[groupId] = options
    }

    // MARK: - Groups

    /// Every HomeKit group, hidden ones included, except those the user
    /// already made in Itsyhome.
    func homeKitGroups(in data: MenuData) -> [DeviceGroup] {
        HomeKitGroups.leavingOutDuplicates(
            of: deviceGroups,
            from: HomeKitGroups.groups(in: data, options: homeKitGroupOptions),
            in: data
        )
    }

    func visibleHomeKitGroups(in data: MenuData) -> [DeviceGroup] {
        let hidden = hiddenHomeKitGroupIds
        return homeKitGroups(in: data).filter { !hidden.contains($0.id) }
    }

    /// The user's own groups, then the HomeKit groups that show.
    func allGroups(in data: MenuData) -> [DeviceGroup] {
        deviceGroups + visibleHomeKitGroups(in: data)
    }

    /// For Settings and Favourites: like a device, a group hidden in its room
    /// can still be a favourite.
    func groupsIncludingHidden(in data: MenuData) -> [DeviceGroup] {
        deviceGroups + homeKitGroups(in: data)
    }
}
