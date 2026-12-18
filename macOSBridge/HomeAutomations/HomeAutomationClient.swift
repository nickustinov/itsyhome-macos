//
//  HomeAutomationClient.swift
//  macOSBridge
//
//  Reads and changes the home hub's automations, through the Catalyst side of
//  the app
//

import Foundation

struct HomeAutomationClient {

    /// Gets the error's text, or nil.
    typealias Completion = (String?) -> Void

    /// Nil while HomeKit has no home yet.
    var load: () -> HomeAutomationData?
    var save: (HomeAutomationChange, @escaping Completion) -> Void
    var delete: (HomeAutomation, @escaping Completion) -> Void
    var run: ([HomeAutomation.Action], @escaping Completion) -> Void

    static func homeKit(_ bridge: @escaping () -> Mac2iOS?) -> HomeAutomationClient {
        HomeAutomationClient(
            load: {
                guard let json = bridge()?.automationsJSON?() else { return nil }
                return try? JSONDecoder().decode(HomeAutomationData.self, from: Data(json.utf8))
            },
            save: { change, completion in
                guard let bridge = bridge(), let json = encode(change) else { return completion(unavailable) }
                bridge.saveAutomation?(json, completion: completion)
            },
            delete: { automation, completion in
                guard let bridge = bridge(), let id = automation.id.uuid else { return completion(unavailable) }
                bridge.deleteAutomation?(identifier: id, completion: completion)
            },
            run: { actions, completion in
                guard let bridge = bridge(), let json = encode(actions) else { return completion(unavailable) }
                bridge.runAutomationActions?(json, completion: completion)
            }
        )
    }

    private static func encode(_ value: some Encodable) -> String? {
        (try? JSONEncoder().encode(value)).map { String(decoding: $0, as: UTF8.self) }
    }

    private static let unavailable = String(localized: "home_automations.error.no_home", defaultValue: "Apple Home isn't available.", bundle: .macOSBridge)
}

extension HomeAutomationData.Group {
    init(_ group: DeviceGroup, rooms: [RoomData]) {
        self.init(name: group.name, room: rooms.first { $0.uniqueIdentifier == group.roomId }?.name, devices: group.deviceIds)
    }
}

extension HomeAutomationChange {
    init(_ original: HomeAutomation?, _ edited: HomeAutomation) {
        self.init(
            original: original,
            edited: edited,
            actionsName: String(localized: "home_automations.actions_scene", defaultValue: "\(edited.name) actions", bundle: .macOSBridge).homeKitName
        )
    }
}
