//
//  CloudSyncTranslator.swift
//  macOSBridge
//
//  Translates device-specific UUIDs to stable room::accessory::service names for cross-device sync
//

import Foundation

struct CloudSyncTranslator {

    enum IdType: String {
        case service  // orderedFavouriteIds can contain service, scene and group favourite IDs
        case scene
        case room
        case camera
        case homeKitGroup
        case group  // The user's own groups and HomeKit's
        case pin  // Anything pinned to the menu bar
    }

    /// Every name this Mac has seen. After a rename in the Home app the cloud
    /// still holds the old one, and a name that stands for nothing would drop
    /// the item from the list.
    struct KnownNames: Codable, Equatable {
        /// "<type>|<name>" → the ids that had the name
        fileprivate(set) var ids: [String: [String]] = [:]
        /// "<type>|<id>" → the latest name
        fileprivate(set) var latest: [String: String] = [:]
    }

    var knownNames = KnownNames()

    // Bidirectional lookups built from MenuData
    private(set) var serviceIdToStable: [String: String] = [:]
    /// Services of one accessory can share a name (a curtain and its motion
    /// sensor), so a stable name can stand for several. Controls come first.
    private(set) var stableToServiceIds: [String: [String]] = [:]
    private(set) var sceneIdToName: [String: String] = [:]
    private(set) var sceneNameToId: [String: String] = [:]
    private(set) var roomIdToName: [String: String] = [:]
    private(set) var roomNameToId: [String: String] = [:]
    private(set) var cameraIdToName: [String: String] = [:]
    private(set) var cameraNameToId: [String: String] = [:]
    private(set) var homeKitGroupIdToName: [String: String] = [:]
    private(set) var homeKitGroupNameToId: [String: String] = [:]
    private(set) var groupIds: Set<String> = []

    private static let groupPrefix = "group::"
    /// HomeKit gives a group a different id on every Mac, so it goes by name.
    private static let homeKitGroupPrefix = "hkgroup::"

    var hasData: Bool { !serviceIdToStable.isEmpty }

    // MARK: - Build lookups

    mutating func updateGroupIds(_ ids: Set<String>) {
        groupIds = ids
    }

    mutating func updateMenuData(_ data: MenuData) {
        let roomLookup = data.roomLookup()

        serviceIdToStable.removeAll()
        stableToServiceIds.removeAll()
        sceneIdToName.removeAll()
        sceneNameToId.removeAll()
        roomIdToName = roomLookup
        roomNameToId = Dictionary(data.rooms.map { ($0.name, $0.uniqueIdentifier) }, uniquingKeysWith: { first, _ in first })

        for accessory in data.accessories {
            let roomName = accessory.roomIdentifier.flatMap { roomLookup[$0] } ?? "Unknown"
            let sensors = accessory.services.filter { ServiceTypes.readOnlySensors.contains($0.serviceType) }
            let controls = accessory.services.filter { !ServiceTypes.readOnlySensors.contains($0.serviceType) }
            for service in controls + sensors {
                let stable = "\(roomName)::\(accessory.name)::\(service.name)"
                serviceIdToStable[service.uniqueIdentifier] = stable
                stableToServiceIds[stable, default: []].append(service.uniqueIdentifier)
            }
        }

        for scene in data.scenes {
            sceneIdToName[scene.uniqueIdentifier] = scene.name
            sceneNameToId[scene.name] = scene.uniqueIdentifier
        }

        cameraIdToName.removeAll()
        cameraNameToId.removeAll()
        for camera in data.cameras {
            cameraIdToName[camera.uniqueIdentifier] = camera.name
            cameraNameToId[camera.name] = camera.uniqueIdentifier
        }

        homeKitGroupIdToName.removeAll()
        homeKitGroupNameToId.removeAll()
        for group in data.serviceGroups {
            let id = HomeKitGroups.id(for: group.uniqueIdentifier)
            homeKitGroupIdToName[id] = group.name
            homeKitGroupNameToId[group.name] = id
        }
    }

    // MARK: - Known names

    private func idToName(_ type: IdType) -> [String: String] {
        switch type {
        case .service: return serviceIdToStable
        case .scene: return sceneIdToName
        case .room: return roomIdToName
        case .camera: return cameraIdToName
        case .homeKitGroup: return homeKitGroupIdToName
        case .group, .pin: return [:]
        }
    }

    /// Adds the current names. Returns true when something known has a new name.
    mutating func learnNames() -> Bool {
        var renamed = false
        for type in [IdType.service, .scene, .room, .camera, .homeKitGroup] {
            for (id, name) in idToName(type) {
                let idKey = "\(type.rawValue)|\(id)"
                let nameKey = "\(type.rawValue)|\(name)"
                if let latest = knownNames.latest[idKey], latest != name {
                    renamed = true
                }
                knownNames.latest[idKey] = name
                if knownNames.ids[nameKey]?.contains(id) != true {
                    knownNames.ids[nameKey, default: []].append(id)
                }
            }
        }
        return renamed
    }

    /// Items still here that had `name` before.
    private func renamedIds(_ name: String, type: IdType) -> [String] {
        let present = idToName(type)
        return (knownNames.ids["\(type.rawValue)|\(name)"] ?? []).filter { present[$0] != nil }
    }

    private func serviceIds(named name: String) -> [String] {
        stableToServiceIds[name] ?? renamedIds(name, type: .service)
    }

    private func sceneId(named name: String) -> String? {
        sceneNameToId[name] ?? renamedIds(name, type: .scene).first
    }

    private func roomId(named name: String) -> String? {
        roomNameToId[name] ?? renamedIds(name, type: .room).first
    }

    private func cameraId(named name: String) -> String? {
        cameraNameToId[name] ?? renamedIds(name, type: .camera).first
    }

    private func homeKitGroupId(named name: String) -> String? {
        homeKitGroupNameToId[name] ?? renamedIds(name, type: .homeKitGroup).first
    }

    /// The user's own groups have the same id on every Mac.
    private func groupToStable(_ id: String) -> String? {
        guard HomeKitGroups.isHomeKitGroupId(id) else { return id }
        return homeKitGroupIdToName[id].map { Self.homeKitGroupPrefix + $0 }
    }

    private func groupFromStable(_ stable: String) -> String? {
        guard stable.hasPrefix(Self.homeKitGroupPrefix) else { return stable }
        return homeKitGroupId(named: String(stable.dropFirst(Self.homeKitGroupPrefix.count)))
    }

    // MARK: - ID translation

    func translateIdsToStable(_ ids: [String], type: IdType) -> [String] {
        let result = ids.compactMap { id -> String? in
            switch type {
            case .service:
                if let groupId = FavouriteGroups.groupId(fromFavourite: id) {
                    return groupToStable(groupId).map(FavouriteGroups.favouriteId)
                }
                return serviceIdToStable[id] ?? sceneIdToName[id]
            case .scene:
                return sceneIdToName[id]
            case .room:
                return roomIdToName[id]
            case .camera:
                return cameraIdToName[id]
            case .homeKitGroup:
                return homeKitGroupIdToName[id]
            case .group:
                return groupToStable(id)
            case .pin:
                return pinToStable(id)
            }
        }
        return result
    }

    /// `current` is this Mac's saved list: it decides which of the services
    /// sharing a name is meant. Without it a favourite curtain came back as
    /// its motion sensor on every launch (#185).
    func translateStableToIds(_ names: [String], type: IdType, current: [String] = []) -> [String] {
        var used: Set<String> = []

        func service(_ candidates: [String]) -> String? {
            let free = candidates.filter { !used.contains($0) }
            guard let id = current.first(where: free.contains) ?? free.first else { return nil }
            used.insert(id)
            return id
        }

        let result = names.compactMap { name -> String? in
            switch type {
            case .service:
                if let stableGroup = FavouriteGroups.groupId(fromFavourite: name) {
                    return groupFromStable(stableGroup).map(FavouriteGroups.favouriteId)
                }
                // A name in use, by a service or a scene, beats an old one
                if stableToServiceIds[name] == nil, let sceneId = sceneNameToId[name] { return sceneId }
                let candidates = serviceIds(named: name)
                return candidates.isEmpty ? sceneId(named: name) : service(candidates)
            case .scene:
                return sceneId(named: name)
            case .room:
                return roomId(named: name)
            case .camera:
                return cameraId(named: name)
            case .homeKitGroup:
                return homeKitGroupId(named: name)
            case .group:
                return groupFromStable(name)
            case .pin:
                guard let stable = name.removing(prefix: Self.servicePrefix) else { return pinFromStable(name) }
                return service(serviceIds(named: stable))
            }
        }
        return result
    }

    // MARK: - Pins

    private static let servicePrefix = "service::"
    private static let autoGroupPrefix = "autogroup::"

    private func pinToStable(_ id: String) -> String? {
        if id == PreferencesManager.scenesSectionPinId { return id }
        if let roomId = id.removing(prefix: PreferencesManager.roomPinId("")) {
            return roomIdToName[roomId].map { Self.roomPrefix + $0 }
        }
        if let sceneId = id.removing(prefix: PreferencesManager.scenePinId("")) {
            return sceneIdToName[sceneId].map { Self.scenePrefix + $0 }
        }
        if let groupId = id.removing(prefix: PreferencesManager.groupPinId("")) {
            if let (roomId, key) = AutoGroups.roomGroupParts(ofId: groupId) {
                return roomIdToName[roomId].map { "\(Self.autoGroupPrefix)\(key)::\($0)" }
            }
            return HomeKitGroups.isHomeKitGroupId(groupId) ? groupToStable(groupId) : Self.groupPrefix + groupId
        }
        return serviceIdToStable[id].map { Self.servicePrefix + $0 }
    }

    private func pinFromStable(_ stable: String) -> String? {
        if stable == PreferencesManager.scenesSectionPinId { return stable }
        if let name = stable.removing(prefix: Self.roomPrefix) {
            return roomId(named: name).map(PreferencesManager.roomPinId)
        }
        if let name = stable.removing(prefix: Self.scenePrefix) {
            return sceneId(named: name).map(PreferencesManager.scenePinId)
        }
        if let rest = stable.removing(prefix: Self.autoGroupPrefix), let separator = rest.range(of: "::") {
            return roomId(named: String(rest[separator.upperBound...])).map {
                PreferencesManager.groupPinId(AutoGroups.roomGroupId(forKey: String(rest[..<separator.lowerBound]), roomId: $0))
            }
        }
        if let groupId = stable.removing(prefix: Self.groupPrefix) {
            return PreferencesManager.groupPinId(groupId)
        }
        guard stable.hasPrefix(Self.homeKitGroupPrefix) else { return nil }
        return groupFromStable(stable).map(PreferencesManager.groupPinId)
    }

    private func serviceIds(_ names: [String], current: [String]) -> [String] {
        translateStableToIds(names.filter { !serviceIds(named: $0).isEmpty }, type: .service, current: current)
    }

    /// The dictionary entries a stable name stands for, or nil if it isn't a
    /// service. The cloud holds one value per name, so when this Mac has one
    /// for several services sharing it, each keeps its own.
    private func serviceEntries<Value>(_ stable: String, value: Value, current: [String: Value]) -> [String: Value]? {
        let candidates = serviceIds(named: stable)
        guard let first = candidates.first else { return nil }
        let saved = current.filter { candidates.contains($0.key) }
        if saved.count > 1 { return saved }
        return [saved.keys.first ?? first: value]
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data?) -> T? {
        data.flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    // MARK: - Device groups

    func translateDeviceGroupsToCloud(_ data: Data) -> Data? {
        guard let groups = try? JSONDecoder().decode([DeviceGroup].self, from: data) else { return nil }
        let translated = groups.map { group -> [String: Any] in
            let stableIds = group.deviceIds.compactMap { serviceIdToStable[$0] }
            var dict: [String: Any] = ["id": group.id, "name": group.name, "icon": group.icon, "deviceIds": stableIds, "showGroupSwitch": group.showGroupSwitch, "showAsSubmenu": group.showAsSubmenu]
            // Translate roomId to roomName for cross-device sync
            if let roomId = group.roomId, let roomName = roomIdToName[roomId] {
                dict["roomName"] = roomName
            }
            return dict
        }
        return try? JSONSerialization.data(withJSONObject: translated)
    }

    func translateDeviceGroupsFromCloud(_ data: Data, current: Data? = nil) -> Data? {
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        let currentGroups = decode([DeviceGroup].self, from: current) ?? []
        let groups = array.compactMap { dict -> DeviceGroup? in
            guard let id = dict["id"] as? String,
                  let name = dict["name"] as? String,
                  let icon = dict["icon"] as? String,
                  let stableIds = dict["deviceIds"] as? [String] else { return nil }
            let localIds = serviceIds(stableIds, current: currentGroups.first { $0.id == id }?.deviceIds ?? [])
            // Translate roomName back to roomId
            var roomId: String?
            if let roomName = dict["roomName"] as? String {
                roomId = self.roomId(named: roomName)
            }
            let showGroupSwitch = dict["showGroupSwitch"] as? Bool ?? true
            let showAsSubmenu = dict["showAsSubmenu"] as? Bool ?? false
            return DeviceGroup(id: id, name: name, icon: icon, deviceIds: localIds, roomId: roomId, showGroupSwitch: showGroupSwitch, showAsSubmenu: showAsSubmenu)
        }
        return try? JSONEncoder().encode(groups)
    }

    // MARK: - Shortcuts

    func translateShortcutsToCloud(_ data: Data) -> Data? {
        guard let dict = try? JSONDecoder().decode([String: PreferencesManager.ShortcutData].self, from: data) else { return nil }
        var translated: [String: PreferencesManager.ShortcutData] = [:]
        for (id, shortcut) in dict {
            if let stable = serviceIdToStable[id] ?? sceneIdToName[id] {
                translated[stable] = shortcut
            } else if groupIds.contains(id) {
                translated[Self.groupPrefix + id] = shortcut
            } else if let name = homeKitGroupIdToName[id] {
                translated[Self.homeKitGroupPrefix + name] = shortcut
            }
        }
        return try? JSONEncoder().encode(translated)
    }

    func translateShortcutsFromCloud(_ data: Data, current: Data? = nil) -> Data? {
        guard let dict = decode([String: PreferencesManager.ShortcutData].self, from: data) else { return nil }
        let currentShortcuts = decode([String: PreferencesManager.ShortcutData].self, from: current) ?? [:]
        var translated: [String: PreferencesManager.ShortcutData] = [:]
        for (stable, shortcut) in dict {
            if stable.hasPrefix(Self.groupPrefix) {
                let groupId = String(stable.dropFirst(Self.groupPrefix.count))
                translated[groupId] = shortcut
            } else if stable.hasPrefix(Self.homeKitGroupPrefix) {
                if let id = homeKitGroupId(named: String(stable.dropFirst(Self.homeKitGroupPrefix.count))) {
                    translated[id] = shortcut
                }
            } else if let entries = serviceEntries(stable, value: shortcut, current: currentShortcuts) {
                translated.merge(entries) { _, new in new }
            } else if let id = sceneId(named: stable) {
                translated[id] = shortcut
            }
        }
        return try? JSONEncoder().encode(translated)
    }

    // MARK: - Camera overlay accessories

    func translateCameraOverlaysToCloud(_ data: Data) -> Data? {
        guard let dict = try? JSONDecoder().decode([String: [String]].self, from: data) else { return nil }
        var translated: [String: [String]] = [:]
        for (cameraId, serviceIds) in dict {
            guard let cameraName = cameraIdToName[cameraId] else { continue }
            let stableServiceIds = serviceIds.compactMap { serviceIdToStable[$0] }
            if !stableServiceIds.isEmpty {
                translated[cameraName] = stableServiceIds
            }
        }
        return try? JSONEncoder().encode(translated)
    }

    func translateCameraOverlaysFromCloud(_ data: Data, current: Data? = nil) -> Data? {
        guard let dict = decode([String: [String]].self, from: data) else { return nil }
        let currentOverlays = decode([String: [String]].self, from: current) ?? [:]
        var translated: [String: [String]] = [:]
        for (cameraName, stableServiceIds) in dict {
            guard let cameraId = cameraId(named: cameraName) else { continue }
            let localIds = serviceIds(stableServiceIds, current: currentOverlays[cameraId] ?? [])
            if !localIds.isEmpty {
                translated[cameraId] = localIds
            }
        }
        return try? JSONEncoder().encode(translated)
    }

    // MARK: - Custom icons and names

    private static let scenePrefix = "scene::"
    private static let roomPrefix = "room::"
    private static let cameraPrefix = "camera::"

    /// One text per item: its custom icon or the user's own name for it.
    func translateItemValuesToCloud(_ data: Data) -> Data? {
        guard let dict = decode([String: String].self, from: data) else { return nil }
        var translated: [String: String] = [:]
        for (itemId, value) in dict {
            // Try service ID first
            if let stable = serviceIdToStable[itemId] {
                translated[stable] = value
            }
            // Try scene ID
            else if let sceneName = sceneIdToName[itemId] {
                translated[Self.scenePrefix + sceneName] = value
            }
            // Try group ID (groups use their own IDs which are UUIDs)
            else if groupIds.contains(itemId) {
                translated[Self.groupPrefix + itemId] = value
            }
            // Try HomeKit group ID
            else if let groupName = homeKitGroupIdToName[itemId] {
                translated[Self.homeKitGroupPrefix + groupName] = value
            }
            // Try room ID
            else if let roomName = roomIdToName[itemId] {
                translated[Self.roomPrefix + roomName] = value
            }
            // Try camera ID
            else if let cameraName = cameraIdToName[itemId] {
                translated[Self.cameraPrefix + cameraName] = value
            }
        }
        return try? JSONEncoder().encode(translated)
    }

    func translateItemValuesFromCloud(_ data: Data, current: Data? = nil) -> Data? {
        guard let dict = decode([String: String].self, from: data) else { return nil }
        let currentValues = decode([String: String].self, from: current) ?? [:]
        var translated: [String: String] = [:]
        for (stable, value) in dict {
            // A service stable name is "roomName::accessoryName::serviceName".
            // Resolve it first: when a room is named like a reserved prefix
            // ("scene", "group", "room"), the service stable starts with that
            // prefix ("scene::Lamp::Light") and would otherwise be misrouted by
            // the prefix branches below, silently dropping the value.
            if let entries = serviceEntries(stable, value: value, current: currentValues) {
                translated.merge(entries) { _, new in new }
            }
            // Check for scene prefix
            else if stable.hasPrefix(Self.scenePrefix) {
                if let sceneId = sceneId(named: String(stable.dropFirst(Self.scenePrefix.count))) {
                    translated[sceneId] = value
                }
            }
            // Check for group prefix
            else if stable.hasPrefix(Self.groupPrefix) {
                let groupId = String(stable.dropFirst(Self.groupPrefix.count))
                translated[groupId] = value
            }
            // Check for HomeKit group prefix
            else if stable.hasPrefix(Self.homeKitGroupPrefix) {
                if let groupId = homeKitGroupId(named: String(stable.dropFirst(Self.homeKitGroupPrefix.count))) {
                    translated[groupId] = value
                }
            }
            // Check for room prefix
            else if stable.hasPrefix(Self.roomPrefix) {
                if let roomId = roomId(named: String(stable.dropFirst(Self.roomPrefix.count))) {
                    translated[roomId] = value
                }
            }
            // Check for camera prefix
            else if stable.hasPrefix(Self.cameraPrefix) {
                if let cameraId = cameraId(named: String(stable.dropFirst(Self.cameraPrefix.count))) {
                    translated[cameraId] = value
                }
            }
        }
        return try? JSONEncoder().encode(translated)
    }
}

private extension String {
    func removing(prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}
