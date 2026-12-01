//
//  CloudSyncTranslatorRenameTests.swift
//  macOSBridgeTests
//
//  Sync goes by name, so after a rename in the Home app the cloud still holds
//  the old one. This Mac remembers the names it has seen.
//

import XCTest
@testable import macOSBridge

final class CloudSyncTranslatorRenameTests: CloudSyncTranslatorTestCase {

    private let roomId = UUID()
    private let lampId = UUID()
    private let sceneId = UUID()
    private let cameraId = UUID()
    private let groupId = UUID()

    private func makeData(lamp: String = "Lamp", room: String = "Bedroom", scene: String = "Night",
                          camera: String = "Door", group: String = "Ceiling", extra: [AccessoryData] = []) -> MenuData {
        let service = makeService(id: lampId, name: lamp, accessoryName: lamp, roomId: roomId)
        return MenuData(
            homes: [],
            rooms: [RoomData(uniqueIdentifier: roomId, name: room)],
            accessories: [makeAccessory(name: lamp, roomId: roomId, services: [service])] + extra,
            scenes: [SceneData(uniqueIdentifier: sceneId, name: scene)],
            selectedHomeId: nil,
            cameras: [CameraData(uniqueIdentifier: cameraId, name: camera)],
            serviceGroups: [ServiceGroupData(uniqueIdentifier: groupId, name: group, serviceIds: [lampId.uuidString])]
        )
    }

    @discardableResult
    private func load(_ data: MenuData) -> Bool {
        translator.updateMenuData(data)
        return translator.learnNames()
    }

    // MARK: - Old names

    func testFavouriteSurvivesARename() {
        load(makeData())
        let cloud = translator.translateIdsToStable([lampId.uuidString], type: .service)
        load(makeData(lamp: "Reading lamp"))

        XCTAssertEqual(translator.translateStableToIds(cloud, type: .service), [lampId.uuidString])
    }

    func testFavouriteSurvivesARoomRename() {
        load(makeData())
        let cloud = translator.translateIdsToStable([lampId.uuidString], type: .service)
        load(makeData(room: "Guest room"))

        XCTAssertEqual(translator.translateStableToIds(cloud, type: .service), [lampId.uuidString])
    }

    func testRoomSceneAndCameraSurviveARename() {
        load(makeData())
        load(makeData(room: "Guest room", scene: "Sleep", camera: "Porch"))

        XCTAssertEqual(translator.translateStableToIds(["Bedroom"], type: .room), [roomId.uuidString])
        XCTAssertEqual(translator.translateStableToIds(["Night"], type: .scene), [sceneId.uuidString])
        XCTAssertEqual(translator.translateStableToIds(["Night"], type: .service), [sceneId.uuidString])
        XCTAssertEqual(translator.translateStableToIds(["Door"], type: .camera), [cameraId.uuidString])
    }

    func testDeviceGroupSurvivesARename() throws {
        load(makeData())
        let local = try JSONEncoder().encode([DeviceGroup(id: "g1", name: "Group", deviceIds: [lampId.uuidString], roomId: roomId.uuidString)])
        let cloud = try XCTUnwrap(translator.translateDeviceGroupsToCloud(local))
        load(makeData(lamp: "Reading lamp", room: "Guest room"))

        let restored = try XCTUnwrap(translator.translateDeviceGroupsFromCloud(cloud, current: local))

        let group = try XCTUnwrap(JSONDecoder().decode([DeviceGroup].self, from: restored).first)
        XCTAssertEqual(group.deviceIds, [lampId.uuidString])
        XCTAssertEqual(group.roomId, roomId.uuidString)
    }

    func testShortcutOverlayAndIconSurviveARename() throws {
        load(makeData())
        let shortcuts = [lampId.uuidString: PreferencesManager.ShortcutData(keyCode: 5, modifiers: .command)]
        let overlays = [cameraId.uuidString: [lampId.uuidString]]
        let icons = [lampId.uuidString: "star", roomId.uuidString: "bed", sceneId.uuidString: "moon"]
        let cloudShortcuts = try XCTUnwrap(translator.translateShortcutsToCloud(JSONEncoder().encode(shortcuts)))
        let cloudOverlays = try XCTUnwrap(translator.translateCameraOverlaysToCloud(JSONEncoder().encode(overlays)))
        let cloudIcons = try XCTUnwrap(translator.translateItemValuesToCloud(JSONEncoder().encode(icons)))
        load(makeData(lamp: "Reading lamp", room: "Guest room", scene: "Sleep", camera: "Porch"))

        let decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode([String: PreferencesManager.ShortcutData].self,
                                          from: XCTUnwrap(translator.translateShortcutsFromCloud(cloudShortcuts))), shortcuts)
        XCTAssertEqual(try decoder.decode([String: [String]].self,
                                          from: XCTUnwrap(translator.translateCameraOverlaysFromCloud(cloudOverlays))), overlays)
        XCTAssertEqual(try decoder.decode([String: String].self,
                                          from: XCTUnwrap(translator.translateItemValuesFromCloud(cloudIcons))), icons)
    }

    func testNewAccessoryTakesOverANameInUse() {
        load(makeData())
        let other = UUID()
        let service = makeService(id: other, name: "Lamp", accessoryName: "Lamp", roomId: roomId)
        load(makeData(lamp: "Reading lamp", extra: [makeAccessory(name: "Lamp", roomId: roomId, services: [service])]))

        XCTAssertEqual(translator.translateStableToIds(["Bedroom::Lamp::Lamp"], type: .service), [other.uuidString])
    }

    func testRemovedAccessoryDoesNotComeBack() {
        load(makeData())
        translator.updateMenuData(makeMenuData())

        XCTAssertTrue(translator.translateStableToIds(["Bedroom::Lamp::Lamp"], type: .service).isEmpty)
    }

    // MARK: - Learning

    func testReportsARenameOnce() {
        XCTAssertFalse(load(makeData()), "The first look is not a rename")
        XCTAssertFalse(load(makeData()))
        XCTAssertTrue(load(makeData(lamp: "Reading lamp")))
        XCTAssertFalse(load(makeData(lamp: "Reading lamp")))
    }

    func testReportsARenameBackToAnOldName() {
        load(makeData())
        load(makeData(lamp: "Reading lamp"))

        XCTAssertTrue(load(makeData()), "The cloud has the newer name by now")
    }

    func testNewItemIsNotARename() {
        load(makeData())
        let service = makeService(name: "Fan", accessoryName: "Fan", roomId: roomId)

        XCTAssertFalse(load(makeData(extra: [makeAccessory(name: "Fan", roomId: roomId, services: [service])])))
    }

    func testKnownNamesSurviveARelaunch() throws {
        load(makeData())
        let saved = try JSONEncoder().encode(translator.knownNames)

        translator = CloudSyncTranslator()
        translator.knownNames = try JSONDecoder().decode(CloudSyncTranslator.KnownNames.self, from: saved)

        XCTAssertTrue(load(makeData(lamp: "Reading lamp")))
        XCTAssertEqual(translator.translateStableToIds(["Bedroom::Lamp::Lamp"], type: .service), [lampId.uuidString])
    }

    // MARK: - HomeKit groups and own names

    func testHomeKitGroupIconAndShortcutGoByName() throws {
        load(makeData())
        let id = HomeKitGroups.id(for: groupId.uuidString)
        let icons = try XCTUnwrap(translator.translateItemValuesToCloud(JSONEncoder().encode([id: "lightbulb"])))
        let shortcuts = try XCTUnwrap(translator.translateShortcutsToCloud(
            JSONEncoder().encode([id: PreferencesManager.ShortcutData(keyCode: 5, modifiers: .command)])))

        XCTAssertFalse(String(decoding: icons, as: UTF8.self).contains(groupId.uuidString))

        let decoder = JSONDecoder()
        let localIcons = try XCTUnwrap(translator.translateItemValuesFromCloud(icons))
        let localShortcuts = try XCTUnwrap(translator.translateShortcutsFromCloud(shortcuts))
        XCTAssertEqual(try decoder.decode([String: String].self, from: localIcons), [id: "lightbulb"])
        XCTAssertNotNil(try decoder.decode([String: PreferencesManager.ShortcutData].self, from: localShortcuts)[id])
    }

    func testOwnCameraNameGoesByCameraName() throws {
        load(makeData())
        let cloud = try XCTUnwrap(translator.translateItemValuesToCloud(JSONEncoder().encode([cameraId.uuidString: "Front"])))

        let local = try XCTUnwrap(translator.translateItemValuesFromCloud(cloud))

        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: local), [cameraId.uuidString: "Front"])
    }
}
