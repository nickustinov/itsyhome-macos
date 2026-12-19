//
//  PinnedStatusItemTests.swift
//  macOSBridgeTests
//

import AppKit
import XCTest
@testable import macOSBridge

final class PinnedStatusItemTests: XCTestCase {

    private let bridge = RecordingSceneBridge()
    private let sceneId = UUID()
    private let powerId = UUID()

    private var lightingScene: SceneData {
        SceneData(uniqueIdentifier: sceneId, name: "Evening", actions: [
            SceneActionData(characteristicId: powerId, characteristicType: CharacteristicTypes.powerState, targetValue: 1)
        ])
    }

    func testInactiveSceneExecutesOnce() {
        bridge.values[powerId] = false
        PinnedStatusItem.toggleScene(lightingScene, bridge: bridge)

        XCTAssertEqual(bridge.executions, [sceneId])
        XCTAssertTrue(bridge.writes.isEmpty)
    }

    func testActiveSceneTurnsOffLightsWithoutUnlocking() {
        let brightnessId = UUID()
        let lockId = UUID()
        let scene = SceneData(uniqueIdentifier: sceneId, name: "Evening", actions: lightingScene.actions + [
            SceneActionData(characteristicId: brightnessId, characteristicType: CharacteristicTypes.brightness, targetValue: 80),
            SceneActionData(characteristicId: lockId, characteristicType: CharacteristicTypes.lockTargetState, targetValue: 1)
        ])
        bridge.values = [powerId: true, brightnessId: 78, lockId: 1]

        PinnedStatusItem.toggleScene(scene, bridge: bridge)

        XCTAssertTrue(bridge.executions.isEmpty)
        XCTAssertEqual(bridge.writes.count, 2)
        XCTAssertEqual(bridge.writes.first { $0.id == powerId }?.value as? Bool, false)
        XCTAssertEqual(bridge.writes.first { $0.id == brightnessId }?.value as? Int, 0)
        XCTAssertFalse(bridge.writes.contains { $0.id == lockId })
    }

    func testSnapshotSceneExecutesOnEveryClick() {
        let scene = SceneData(uniqueIdentifier: sceneId, name: "Snapshot")
        PinnedStatusItem.toggleScene(scene, bridge: bridge)
        PinnedStatusItem.toggleScene(scene, bridge: bridge)

        XCTAssertEqual(bridge.executions, [sceneId, sceneId])
        XCTAssertTrue(bridge.writes.isEmpty)
    }

    func testMissingCharacteristicExecutesScene() {
        PinnedStatusItem.toggleScene(lightingScene, bridge: bridge)

        XCTAssertEqual(bridge.executions, [sceneId])
        XCTAssertTrue(bridge.writes.isEmpty)
    }

    func testInvalidIdentifierPreventsExecutionAndReversal() throws {
        let data = try JSONEncoder().encode(lightingScene)
        let json = String(decoding: data, as: UTF8.self).replacingOccurrences(of: sceneId.uuidString, with: "invalid")
        let scene = try JSONDecoder().decode(SceneData.self, from: Data(json.utf8))

        PinnedStatusItem.toggleScene(scene, bridge: bridge)
        bridge.values[powerId] = true
        PinnedStatusItem.toggleScene(scene, bridge: bridge)

        XCTAssertTrue(bridge.executions.isEmpty)
        XCTAssertTrue(bridge.writes.isEmpty)
    }

    func testMissingBridgeIsSafe() {
        PinnedStatusItem.toggleScene(lightingScene, bridge: nil)
    }

    @MainActor
    func testOnlyIndividualSceneHasDirectButtonAction() throws {
        _ = NSApplication.shared
        let scene = lightingScene
        let pin = PinnedStatusItem(itemId: scene.uniqueIdentifier, itemName: scene.name, itemType: .scene(scene))
        let button = try XCTUnwrap(pin.statusItem.button)
        XCTAssertNil(pin.statusItem.menu)
        XCTAssertTrue(button.target === pin)
        XCTAssertNotNil(button.action)
        XCTAssertTrue(pin.menu.delegate === pin)

        let section = PinnedStatusItem(itemId: UUID().uuidString, itemName: "Scenes", itemType: .scenesSection([scene]))
        XCTAssertTrue(section.statusItem.menu === section.menu)
    }
}

private final class RecordingSceneBridge: NSObject, Mac2iOS {
    var values: [UUID: Any] = [:]
    var executions: [UUID] = []
    var writes: [(id: UUID, value: Any)] = []
    var homes: [HomeInfo] = []
    var selectedHomeIdentifier: UUID?
    var rooms: [RoomInfo] = []
    var accessories: [AccessoryInfo] = []
    var scenes: [SceneInfo] = []
    func reloadHomeKit() {}
    func executeScene(identifier: UUID) { executions.append(identifier) }
    func readCharacteristic(identifier: UUID) {}
    func writeCharacteristic(identifier: UUID, value: Any) { writes.append((identifier, value)) }
    func getCharacteristicValue(identifier: UUID) -> Any? { values[identifier] }
    func openCameraWindow() {}
    func closeCameraWindow() {}
    func setCameraWindowHidden(_ hidden: Bool) {}
    func getRawHomeKitDump() -> String? { nil }
    func getCameraDebugJSON(entityId: String?, completion: @escaping (String?) -> Void) { completion(nil) }
}
