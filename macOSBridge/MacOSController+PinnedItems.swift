//
//  MacOSController+PinnedItems.swift
//  macOSBridge
//
//  Pinned status items management and hotkey handling
//

import AppKit

extension MacOSController {

    // MARK: - Pinned status items

    func syncPinnedStatusItems() {
        guard let data = shownMenuData else { return }

        let pinnedIds = PreferencesManager.shared.pinnedItemIds

        // Build lookup maps
        let allServices = data.accessories.flatMap { $0.services }
        let serviceLookup = Dictionary(allServices.map { ($0.uniqueIdentifier, $0) }, uniquingKeysWith: { _, last in last })
        let roomLookup = Dictionary(data.rooms.map { ($0.uniqueIdentifier, $0) }, uniquingKeysWith: { _, last in last })
        let sceneLookup = Dictionary(data.scenes.map { ($0.uniqueIdentifier, $0) }, uniquingKeysWith: { _, last in last })
        let deviceGroups = PreferencesManager.shared.allGroups(in: data)

        // Build services by room, filtering out hidden services
        let hiddenServiceIds = PreferencesManager.shared.hiddenServiceIds
        var servicesByRoom: [String: [ServiceData]] = [:]
        for service in allServices {
            if let roomId = service.roomIdentifier, !hiddenServiceIds.contains(service.uniqueIdentifier) {
                servicesByRoom[roomId, default: []].append(service)
            }
        }

        // Determine which pinned items are valid
        var validPinnedItems: [String: PinnedItemType] = [:]
        for pinId in pinnedIds {
            if pinId == PreferencesManager.scenesSectionPinId {
                // Scenes section pin
                let visibleScenes = data.scenes.filter { !PreferencesManager.shared.isHidden(sceneId: $0.uniqueIdentifier) }
                if !visibleScenes.isEmpty {
                    validPinnedItems[pinId] = .scenesSection(visibleScenes)
                }
            } else if pinId.hasPrefix("room:") {
                // Room pin
                let roomId = String(pinId.dropFirst(5))
                if let room = roomLookup[roomId], let services = servicesByRoom[roomId], !services.isEmpty {
                    validPinnedItems[pinId] = .room(room, services)
                }
            } else if pinId.hasPrefix("scene:") {
                // Scene pin
                let sceneId = String(pinId.dropFirst(6))
                if let scene = sceneLookup[sceneId] {
                    validPinnedItems[pinId] = .scene(scene)
                }
            } else if pinId.hasPrefix("group:") {
                // Group pin: a persisted manual group, a HomeKit group, or a
                // synthesized auto group re-resolved from its deterministic id.
                let groupId = String(pinId.dropFirst(6))
                var group = deviceGroups.first(where: { $0.id == groupId })
                if group == nil, AutoGroups.isAutoGroupId(groupId), PreferencesManager.shared.autoGroupsEnabled {
                    group = AutoGroups.resolveGroup(id: groupId, data: data)
                }
                if let group = group {
                    let services = group.resolveServices(in: data)
                    if !services.isEmpty {
                        validPinnedItems[pinId] = .group(group, services)
                    }
                }
            } else {
                // Service pin
                if let service = serviceLookup[pinId], !hiddenServiceIds.contains(pinId) {
                    validPinnedItems[pinId] = .service(service)
                }
            }
        }

        // Remove status items that are no longer valid
        for (itemId, _) in pinnedStatusItems {
            if validPinnedItems[itemId] == nil {
                pinnedStatusItems.removeValue(forKey: itemId)
            }
        }

        // Create or update status items for pinned items
        for (itemId, itemType) in validPinnedItems {
            let itemName: String
            switch itemType {
            case .service(let service):
                itemName = service.name
            case .room(let room, _):
                itemName = room.name
            case .scene(let scene):
                itemName = scene.name
            case .scenesSection:
                itemName = "Scenes"
            case .group(let group, _):
                itemName = group.name
            }

            if let existing = pinnedStatusItems[itemId] {
                existing.itemType = itemType
                existing.rename(to: itemName)
            } else {
                let statusItem = PinnedStatusItem(itemId: itemId, itemName: itemName, itemType: itemType)
                statusItem.delegate = self
                pinnedStatusItems[itemId] = statusItem

                // Load cached values immediately for display
                statusItem.loadInitialValues()

                // Request fresh values for the characteristics
                for charId in statusItem.characteristicIdentifiers {
                    readCharacteristic(identifier: charId)
                }
            }
        }
    }

    func handleHotkeyForFavourite(_ favouriteId: String) {
        guard let data = currentMenuData else { return }

        if let scene = data.scenes.first(where: { $0.uniqueIdentifier == favouriteId }),
           let sceneUUID = UUID(uuidString: scene.uniqueIdentifier) {
            executeScene(identifier: sceneUUID)
            return
        }

        if let group = PreferencesManager.shared.allGroups(in: data).first(where: { $0.id == favouriteId }) {
            toggleGroup(group, in: data)
            return
        }

        for accessory in data.accessories {
            for service in accessory.services {
                if service.uniqueIdentifier == favouriteId {
                    toggleService(service)
                    return
                }
            }
        }
    }

    func toggleGroup(_ group: DeviceGroup, in data: MenuData) {
        let services = group.resolveServices(in: data)
        let commonType = group.commonServiceType(in: data)

        if commonType == ServiceTypes.windowCovering ||
           commonType == ServiceTypes.door ||
           commonType == ServiceTypes.window {
            // Position-based group: average position, toggle between 0/100
            var totalPosition = 0
            var positionCount = 0
            for service in services {
                if let idString = service.currentPositionId, let id = UUID(uuidString: idString) {
                    let position = getCharacteristicValue(identifier: id) as? Int ?? 0
                    totalPosition += position
                    positionCount += 1
                }
            }
            let avgPosition = positionCount > 0 ? totalPosition / positionCount : 0
            let newPosition = avgPosition > 50 ? 0 : 100
            for service in services {
                if let idString = service.targetPositionId, let id = UUID(uuidString: idString) {
                    writeCharacteristic(identifier: id, value: newPosition)
                }
            }
        } else {
            // Power-based group: if any is on, turn all off; if all off, turn all on
            var anyOn = false
            for service in services {
                if let idString = service.powerStateId, let id = UUID(uuidString: idString) {
                    if getCharacteristicValue(identifier: id) as? Bool == true { anyOn = true; break }
                } else if let idString = service.activeId, let id = UUID(uuidString: idString) {
                    if (getCharacteristicValue(identifier: id) as? Int ?? 0) != 0 { anyOn = true; break }
                } else if let idString = service.lockCurrentStateId, let id = UUID(uuidString: idString) {
                    if (getCharacteristicValue(identifier: id) as? Int ?? 1) != 0 { anyOn = true; break }
                }
            }
            let newState = !anyOn
            for service in services {
                if let idString = service.powerStateId, let id = UUID(uuidString: idString) {
                    writeCharacteristic(identifier: id, value: newState)
                } else if let idString = service.activeId, let id = UUID(uuidString: idString) {
                    writeCharacteristic(identifier: id, value: newState ? 1 : 0)
                } else if let idString = service.lockTargetStateId, let id = UUID(uuidString: idString) {
                    writeCharacteristic(identifier: id, value: newState ? 1 : 0)
                }
            }
        }
    }

    func toggleService(_ service: ServiceData) {
        if let idString = service.powerStateId, let id = UUID(uuidString: idString) {
            let current = getCharacteristicValue(identifier: id) as? Bool ?? false
            writeCharacteristic(identifier: id, value: !current)
            return
        }

        if let idString = service.activeId, let id = UUID(uuidString: idString) {
            let current = getCharacteristicValue(identifier: id) as? Int ?? 0
            writeCharacteristic(identifier: id, value: current == 0 ? 1 : 0)
            return
        }

        if let idString = service.lockTargetStateId, let id = UUID(uuidString: idString) {
            let current = getCharacteristicValue(identifier: id) as? Int ?? 1
            writeCharacteristic(identifier: id, value: current == 0 ? 1 : 0)
            return
        }

        if let idString = service.targetPositionId, let id = UUID(uuidString: idString) {
            let current = getCharacteristicValue(identifier: id) as? Int ?? 0
            writeCharacteristic(identifier: id, value: current > 50 ? 0 : 100)
            return
        }

        if let idString = service.targetDoorStateId, let id = UUID(uuidString: idString) {
            let current = getCharacteristicValue(identifier: id) as? Int ?? 1
            writeCharacteristic(identifier: id, value: current == 0 ? 1 : 0)
            return
        }

        if let idString = service.targetHeatingCoolingStateId, let id = UUID(uuidString: idString) {
            let current = getCharacteristicValue(identifier: id) as? Int ?? 0
            writeCharacteristic(identifier: id, value: current == 0 ? 3 : 0)
            return
        }

        if let idString = service.brightnessId, let id = UUID(uuidString: idString) {
            let current = getCharacteristicValue(identifier: id) as? Int ?? 0
            writeCharacteristic(identifier: id, value: current > 0 ? 0 : 100)
            return
        }

        if let idString = service.securitySystemTargetStateId, let id = UUID(uuidString: idString) {
            let current = getCharacteristicValue(identifier: id) as? Int ?? 3
            writeCharacteristic(identifier: id, value: current == 3 ? 0 : 3)
            return
        }
    }
}
