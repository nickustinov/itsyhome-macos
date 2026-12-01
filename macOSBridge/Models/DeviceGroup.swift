//
//  DeviceGroup.swift
//  macOSBridge
//
//  Model for device groups
//

import Foundation

struct DeviceGroup: Codable, Identifiable {
    let id: String
    var name: String
    var icon: String
    var deviceIds: [String]  // Service unique identifiers
    var roomId: String?  // Room this group belongs to, nil = global group
    var showGroupSwitch: Bool  // Show the group toggle row
    var showAsSubmenu: Bool  // Render as expandable submenu with individual devices
    var isHomeKit = false  // Kept in Apple Home (see HomeKitGroups), never stored

    enum CodingKeys: String, CodingKey {
        case id, name, icon, deviceIds, roomId, showGroupSwitch, showAsSubmenu
    }

    init(id: String = UUID().uuidString, name: String, icon: String = "squares-four", deviceIds: [String] = [], roomId: String? = nil, showGroupSwitch: Bool = true, showAsSubmenu: Bool = false) {
        self.id = id
        self.name = name
        self.icon = icon
        self.deviceIds = deviceIds
        self.roomId = roomId
        self.showGroupSwitch = showGroupSwitch
        self.showAsSubmenu = showAsSubmenu
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        icon = try container.decode(String.self, forKey: .icon)
        deviceIds = try container.decode([String].self, forKey: .deviceIds)
        roomId = try container.decodeIfPresent(String.self, forKey: .roomId)
        showGroupSwitch = try container.decodeIfPresent(Bool.self, forKey: .showGroupSwitch) ?? true
        showAsSubmenu = try container.decodeIfPresent(Bool.self, forKey: .showAsSubmenu) ?? false
    }

    /// Returns true if all devices in the group are of the same type
    func isHomogeneous(in data: MenuData) -> Bool {
        let services = resolveServices(in: data)
        guard let firstType = services.first?.serviceType else { return true }
        return services.allSatisfy { $0.serviceType == firstType }
    }

    /// Returns the common service type if homogeneous, nil otherwise
    func commonServiceType(in data: MenuData) -> String? {
        let services = resolveServices(in: data)
        guard let firstType = services.first?.serviceType else { return nil }
        return services.allSatisfy { $0.serviceType == firstType } ? firstType : nil
    }

    /// Resolves device IDs to actual ServiceData objects
    func resolveServices(in data: MenuData) -> [ServiceData] {
        let allServices = data.accessories.flatMap { $0.services }
        let serviceDict = Dictionary(allServices.map { ($0.uniqueIdentifier, $0) }, uniquingKeysWith: { _, last in last })
        return deviceIds.compactMap { serviceDict[$0] }
    }

    /// Infers an appropriate icon based on the devices in the group
    static func inferIcon(for deviceIds: [String], in data: MenuData) -> String {
        let allServices = data.accessories.flatMap { $0.services }
        let serviceDict = Dictionary(allServices.map { ($0.uniqueIdentifier, $0) }, uniquingKeysWith: { _, last in last })
        let services = deviceIds.compactMap { serviceDict[$0] }

        guard let firstType = services.first?.serviceType else {
            return PhosphorIcon.defaultGroupIcon
        }

        // If homogeneous, use type-specific icon from centralized mapping
        if services.allSatisfy({ $0.serviceType == firstType }) {
            return PhosphorIcon.defaultIconName(for: firstType)
        }

        return PhosphorIcon.defaultGroupIcon
    }
}
