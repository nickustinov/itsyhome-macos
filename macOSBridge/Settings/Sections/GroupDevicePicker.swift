//
//  GroupDevicePicker.swift
//  macOSBridge
//
//  The devices the group editor offers, and the ones picked
//

import Foundation

/// Searching and filtering change what is listed, never what is picked.
struct GroupDevicePicker {

    enum Filter: Equatable {
        case all
        case selected
        /// Key of an auto group, such as "lights".
        case kind(String)
    }

    /// A room's devices; no name for devices without a room.
    struct Section {
        let roomName: String?
        let services: [ServiceData]
    }

    var query = ""
    var filter = Filter.all
    /// The group's room, listed first.
    var roomId: String?
    /// Whether the group can have devices from its room only.
    var isLimitedToRoom = false

    private let rooms: [RoomData]
    private let services: [ServiceData]
    private let savedIds: [String]
    private var selectedIds: Set<String>

    init(group: DeviceGroup?, data: MenuData) {
        rooms = data.rooms
        roomId = group?.roomId
        savedIds = group?.deviceIds ?? []
        selectedIds = Set(savedIds)

        // Read-only sensors too: they show as rows in submenu groups and the
        // group's switch leaves them alone.
        let all = data.accessories.flatMap(\.services)
        if let group, group.isHomeKit, let roomId = group.roomId {
            services = all.filter { $0.roomIdentifier == roomId } // it stays in its room
        } else {
            services = all
        }
    }

    // MARK: - Listing

    /// The kinds of devices there are, in auto group order.
    var kinds: [String] {
        let types = Set(services.map(\.serviceType))
        return AutoGroups.definitions.filter { !$0.serviceTypes.isDisjoint(with: types) }.map(\.key)
    }

    var sections: [Section] {
        let words = query.split(whereSeparator: \.isWhitespace)
        return offeredSections.compactMap { section in
            let found = section.services.filter { service in
                passesFilter(service) && words.allSatisfy { word in
                    [service.name, section.roomName ?? ""].contains {
                        $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                    }
                }
            }
            return found.isEmpty ? nil : Section(roomName: section.roomName, services: found)
        }
    }

    private func passesFilter(_ service: ServiceData) -> Bool {
        switch filter {
        case .all:
            return true
        case .selected:
            return isSelected(service.uniqueIdentifier)
        case .kind(let key):
            return AutoGroups.definitions.first { $0.key == key }?.serviceTypes.contains(service.serviceType) == true
        }
    }

    /// Everything that can be picked, whatever the search and filter.
    private var offeredSections: [Section] {
        let byRoom = Dictionary(grouping: offeredServices, by: \.roomIdentifier)
        let sortedRooms = rooms.sorted { a, b in
            if (a.uniqueIdentifier == roomId) != (b.uniqueIdentifier == roomId) { return a.uniqueIdentifier == roomId }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        let knownRooms = Set(rooms.map(\.uniqueIdentifier))
        let roomless = offeredServices.filter { service in
            service.roomIdentifier.map { !knownRooms.contains($0) } ?? true
        }

        let all = sortedRooms.map { (name: Optional($0.name), services: byRoom[$0.uniqueIdentifier] ?? []) } + [(name: nil, services: roomless)]
        return all.filter { !$0.services.isEmpty }.map { room in
            Section(roomName: room.name, services: room.services.sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            })
        }
    }

    private var offeredServices: [ServiceData] {
        isLimitedToRoom ? services.filter { $0.roomIdentifier == roomId } : services
    }

    // MARK: - Picking

    func isSelected(_ id: String) -> Bool {
        selectedIds.contains(id)
    }

    mutating func toggle(_ id: String) {
        if selectedIds.remove(id) == nil {
            selectedIds.insert(id)
        }
    }

    /// Picked devices that are in the list.
    var selectedCount: Int {
        offeredServices.filter { isSelected($0.uniqueIdentifier) }.count
    }

    /// What to save: the group's own order, then the newly picked devices.
    var deviceIds: [String] {
        let kept = savedIds.filter(isSelected)
        let picked = offeredSections.flatMap(\.services).map(\.uniqueIdentifier).filter(isSelected)
        return kept + picked.filter { !kept.contains($0) }
    }
}
