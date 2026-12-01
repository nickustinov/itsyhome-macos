//
//  HomeKitGroups.swift
//  macOSBridge
//
//  Groups made in the Home app, shown next to Itsyhome's own
//

import Foundation

/// HomeKit owns a group's name and members, Itsyhome how it looks. Like auto
/// groups they are built from the menu data and never stored, so nothing has to
/// be imported or kept in step.
enum HomeKitGroups {

    /// How Itsyhome shows a HomeKit group. The default folds its devices into
    /// a submenu, as the Home app does.
    struct Options: Codable, Equatable {
        var showGroupSwitch = true
        var showAsSubmenu = true
        /// The user's order; members missing here follow in HomeKit's.
        var memberOrder: [String] = []
    }

    // MARK: - Ids

    private static let idPrefix = "homekit:"

    static func id(for homeKitId: String) -> String { idPrefix + homeKitId }

    static func isHomeKitGroupId(_ id: String) -> Bool { id.hasPrefix(idPrefix) }

    static func homeKitId(of id: String) -> UUID? {
        guard isHomeKitGroupId(id) else { return nil }
        return UUID(uuidString: String(id.dropFirst(idPrefix.count)))
    }

    // MARK: - Building

    static func groups(in data: MenuData, options: [String: Options]) -> [DeviceGroup] {
        let services = Dictionary(
            data.accessories.flatMap(\.services).map { ($0.uniqueIdentifier, $0) },
            uniquingKeysWith: { _, last in last }
        )
        return data.serviceGroups.compactMap { homeKitGroup in
            let id = id(for: homeKitGroup.uniqueIdentifier)
            let options = options[id] ?? Options()
            let shown = homeKitGroup.serviceIds.filter { services[$0] != nil }
            guard !shown.isEmpty else { return nil }

            let ordered = options.memberOrder.filter(shown.contains)
            let memberIds = ordered + shown.filter { !ordered.contains($0) }
            // A group has no room in HomeKit: it is in its members' room.
            let rooms = Set(memberIds.map { services[$0]?.roomIdentifier })

            var group = DeviceGroup(
                id: id,
                name: homeKitGroup.name,
                icon: DeviceGroup.inferIcon(for: memberIds, in: data),
                deviceIds: memberIds,
                roomId: rooms.count == 1 ? rooms.first ?? nil : nil,
                showGroupSwitch: options.showGroupSwitch,
                showAsSubmenu: options.showAsSubmenu
            )
            group.isHomeKit = true
            return group
        }
    }

    /// Drops the groups with exactly the devices of one of the user's own,
    /// which people made by hand before HomeKit's showed.
    static func leavingOutDuplicates(of ownGroups: [DeviceGroup], from homeKitGroups: [DeviceGroup], in data: MenuData) -> [DeviceGroup] {
        guard !homeKitGroups.isEmpty else { return [] }
        let ownMembers = Set(ownGroups.map { Set($0.resolveServices(in: data).map(\.uniqueIdentifier)) })
        return homeKitGroups.filter { !ownMembers.contains(Set($0.deviceIds)) }
    }

    /// Devices that show inside these groups instead of as rows of their own.
    static func foldedServiceIds(in groups: [DeviceGroup]) -> Set<String> {
        Set(groups.filter(\.isHomeKit).flatMap(\.deviceIds))
    }

    /// What to change in HomeKit. Comparing with the members that were shown
    /// keeps the ones Itsyhome doesn't show.
    static func memberChanges(from shown: [String], to selected: [String]) -> (added: [String], removed: [String]) {
        (selected.filter { !shown.contains($0) }, shown.filter { !selected.contains($0) })
    }
}
