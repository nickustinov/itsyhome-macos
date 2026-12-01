//
//  CustomNamesTests.swift
//  macOSBridgeTests
//
//  The user's own names for devices and cameras (#66, #186)
//

import XCTest
@testable import macOSBridge

final class CustomNamesTests: XCTestCase {

    private let prefs = PreferencesManager.shared
    private let testHomeId = "test-home-\(UUID().uuidString)"
    private let roomId = UUID()
    private let shadeId = UUID()
    private let batteryId = UUID()
    private let cameraId = UUID()

    override func setUp() {
        super.setUp()
        prefs.currentHomeId = testHomeId
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: "customNames_\(testHomeId)")
        prefs.currentHomeId = nil
        super.tearDown()
    }

    private func makeData() -> MenuData {
        let shade = TestDataFactory.makeService(
            id: shadeId, name: "Office Shades Left", accessoryName: "Office Shades Left",
            roomId: roomId, serviceType: ServiceTypes.windowCovering)
        let light = TestDataFactory.makeService(
            id: batteryId, name: "Night light", accessoryName: "Office Shades Left", roomId: roomId)
        return MenuData(
            homes: [],
            rooms: [RoomData(uniqueIdentifier: roomId, name: "Office")],
            accessories: [TestDataFactory.makeAccessory(name: "Office Shades Left", roomId: roomId, services: [shade, light])],
            scenes: [],
            selectedHomeId: UUID(),
            hasCameras: true,
            cameras: [CameraData(uniqueIdentifier: cameraId, name: "Driveway - Fluent", entityId: "camera.driveway", hasMotionSensor: true)],
            serviceGroups: [ServiceGroupData(uniqueIdentifier: UUID(), name: "Shades", serviceIds: [shadeId.uuidString])],
            canEditHome: true
        )
    }

    // MARK: - Applying names

    func testRenamesServiceAndKeepsItsOriginalName() {
        let data = makeData().renaming([shadeId.uuidString: "Left"])

        let service = data.accessories[0].services[0]
        XCTAssertEqual(service.name, "Left")
        XCTAssertEqual(service.originalName, "Office Shades Left")
        XCTAssertEqual(data.accessories[0].services[1].name, "Night light")
        XCTAssertNil(data.accessories[0].services[1].originalName)
    }

    func testAccessoryFollowsTheServiceItIsNamedAfter() {
        XCTAssertEqual(makeData().renaming([shadeId.uuidString: "Left"]).accessories[0].name, "Left")
        XCTAssertEqual(makeData().renaming([batteryId.uuidString: "Lamp"]).accessories[0].name, "Office Shades Left")
    }

    func testRenamesCamera() {
        let camera = makeData().renaming([cameraId.uuidString: "Driveway"]).cameras[0]

        XCTAssertEqual(camera.name, "Driveway")
        XCTAssertEqual(camera.entityId, "camera.driveway")
        XCTAssertTrue(camera.hasMotionSensor)
    }

    func testKeepsEverythingElse() {
        let data = makeData()
        let renamed = data.renaming([shadeId.uuidString: "Left"])

        XCTAssertEqual(renamed.selectedHomeId, data.selectedHomeId)
        XCTAssertEqual(renamed.rooms.map(\.name), ["Office"])
        XCTAssertTrue(renamed.hasCameras)
        XCTAssertEqual(renamed.serviceGroups.map(\.name), ["Shades"])
        XCTAssertTrue(renamed.canEditHome)
    }

    func testRenamingTwiceKeepsTheFirstOriginalName() {
        let data = makeData().renaming([shadeId.uuidString: "Left"]).renaming([shadeId.uuidString: "West"])

        XCTAssertEqual(data.accessories[0].services[0].name, "West")
        XCTAssertEqual(data.accessories[0].services[0].originalName, "Office Shades Left")
    }

    func testOwnNameIsShownInFull() {
        let service = makeData().renaming([shadeId.uuidString: "Office left"]).accessories[0].services[0]

        XCTAssertEqual(service.strippingRoomName("Office").name, "Office left")
    }

    // MARK: - Storage

    func testStoresAndClearsName() {
        prefs.setCustomName("Left", for: shadeId.uuidString)
        XCTAssertEqual(prefs.customName(for: shadeId.uuidString), "Left")
        XCTAssertEqual(CustomNames.stored(homeId: testHomeId), [shadeId.uuidString: "Left"])

        prefs.setCustomName(nil, for: shadeId.uuidString)
        XCTAssertNil(prefs.customName(for: shadeId.uuidString))
    }

    func testBlankNameClears() {
        prefs.setCustomName("Left", for: shadeId.uuidString)
        prefs.setCustomName("  ", for: shadeId.uuidString)

        XCTAssertNil(prefs.customName(for: shadeId.uuidString))
    }

    func testTrimsName() {
        prefs.setCustomName(" Left ", for: shadeId.uuidString)

        XCTAssertEqual(prefs.customName(for: shadeId.uuidString), "Left")
    }
}
