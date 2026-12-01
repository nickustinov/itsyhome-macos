//
//  CustomNames.swift
//  Itsyhome
//
//  The user's own names for devices and cameras, shown only in Itsyhome
//

import Foundation

/// Set in Settings and also read by the camera panel, which share the process
/// and its defaults but not their code.
enum CustomNames {

    static let key = "customNames"

    /// Names by service or camera id. Home Assistant has no home id.
    static func stored(homeId: String?, in defaults: UserDefaults = .standard) -> [String: String] {
        let homeKey = homeId.map { "\(key)_\($0)" } ?? key
        guard let data = defaults.data(forKey: homeKey) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }
}

extension MenuData {

    /// A copy for display, with the user's own names. Webhooks, links and sync
    /// go by the real names, so they never get this copy.
    func renaming(_ names: [String: String]) -> MenuData {
        guard !names.isEmpty else { return self }
        return MenuData(
            homes: homes,
            rooms: rooms,
            accessories: accessories.map { $0.renaming(names) },
            scenes: scenes,
            selectedHomeId: selectedHomeId.flatMap(UUID.init),
            hasCameras: hasCameras,
            cameras: cameras.map { $0.renaming(names) },
            serviceGroups: serviceGroups,
            canEditHome: canEditHome
        )
    }
}

private extension AccessoryData {

    func renaming(_ names: [String: String]) -> AccessoryData {
        let services = services.map { service in
            names[service.uniqueIdentifier].map(service.renamed) ?? service
        }
        // Lists that go by accessory, like Batteries, follow the service the
        // accessory is named after.
        let ownName = services.first { $0.originalName == name }?.name
        return AccessoryData(
            uniqueIdentifier: uniqueIdentifier,
            name: ownName ?? name,
            roomIdentifier: roomIdentifier,
            services: services,
            isReachable: isReachable
        )
    }
}

private extension CameraData {

    func renaming(_ names: [String: String]) -> CameraData {
        guard let ownName = names[uniqueIdentifier], let id = UUID(uuidString: uniqueIdentifier) else { return self }
        return CameraData(uniqueIdentifier: id, name: ownName, entityId: entityId, hasMotionSensor: hasMotionSensor)
    }
}
