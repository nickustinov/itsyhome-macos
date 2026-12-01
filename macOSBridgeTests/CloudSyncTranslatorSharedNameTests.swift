//
//  CloudSyncTranslatorSharedNameTests.swift
//  macOSBridgeTests
//
//  Services of one accessory can share a name, e.g. a curtain and its motion
//  sensor, so one stable name can stand for several services (#185)
//

import XCTest
@testable import macOSBridge

final class CloudSyncTranslatorSharedNameTests: CloudSyncTranslatorTestCase {

    private let roomId = UUID()
    private let cameraId = UUID()
    private let curtain = UUID().uuidString
    private let motion = UUID().uuidString
    private let stable = "Bedroom::Curtain::Curtain"

    override func setUp() {
        super.setUp()
        load(sensorFirst: false)
    }

    private func load(sensorFirst: Bool) {
        let curtainService = makeService(
            id: UUID(uuidString: curtain)!, name: "Curtain", accessoryName: "Curtain",
            roomId: roomId, serviceType: ServiceTypes.windowCovering)
        let motionService = makeService(
            id: UUID(uuidString: motion)!, name: "Curtain", accessoryName: "Curtain",
            roomId: roomId, serviceType: ServiceTypes.motionSensor)
        let services = sensorFirst ? [motionService, curtainService] : [curtainService, motionService]
        translator.updateMenuData(makeMenuData(
            rooms: [RoomData(uniqueIdentifier: roomId, name: "Bedroom")],
            accessories: [makeAccessory(name: "Curtain", roomId: roomId, services: services)],
            cameras: [CameraData(uniqueIdentifier: cameraId, name: "Hallway")]
        ))
    }

    private func roundTrip(_ ids: [String]) -> [String] {
        let names = translator.translateIdsToStable(ids, type: .service)
        return translator.translateStableToIds(names, type: .service, current: ids)
    }

    // MARK: - Id lists

    func testControlStaysControl() {
        for sensorFirst in [false, true] {
            load(sensorFirst: sensorFirst)
            XCTAssertEqual(roundTrip([curtain]), [curtain])
        }
    }

    func testSensorStaysSensor() {
        for sensorFirst in [false, true] {
            load(sensorFirst: sensorFirst)
            XCTAssertEqual(roundTrip([motion]), [motion])
        }
    }

    func testBothStayInTheirOrder() {
        XCTAssertEqual(roundTrip([curtain, motion]), [curtain, motion])
        XCTAssertEqual(roundTrip([motion, curtain]), [motion, curtain])
    }

    func testNewMacPicksControlOverSensor() {
        for sensorFirst in [false, true] {
            load(sensorFirst: sensorFirst)
            XCTAssertEqual(translator.translateStableToIds([stable], type: .service), [curtain])
        }
    }

    func testNewMacResolvesBothWhenBothAreSaved() {
        XCTAssertEqual(
            Set(translator.translateStableToIds([stable, stable], type: .service)),
            [curtain, motion])
    }

    func testMoreNamesThanServicesAddsNoDuplicates() {
        XCTAssertEqual(
            translator.translateStableToIds([stable, stable, stable], type: .service).count, 2)
    }

    // MARK: - Device groups

    func testDeviceGroupKeepsControlAndSensor() throws {
        for member in [curtain, motion] {
            let local = try JSONEncoder().encode(
                [DeviceGroup(id: "g1", name: "Group", icon: "folder", deviceIds: [member])])
            let cloud = try XCTUnwrap(translator.translateDeviceGroupsToCloud(local))

            let restored = try XCTUnwrap(translator.translateDeviceGroupsFromCloud(cloud, current: local))

            let groups = try JSONDecoder().decode([DeviceGroup].self, from: restored)
            XCTAssertEqual(groups.first?.deviceIds, [member])
        }
    }

    // MARK: - Camera overlays

    func testCameraOverlayKeepsControlAndSensor() throws {
        for member in [curtain, motion] {
            let overlays = [cameraId.uuidString: [member]]
            let local = try JSONEncoder().encode(overlays)
            let cloud = try XCTUnwrap(translator.translateCameraOverlaysToCloud(local))

            let restored = try XCTUnwrap(translator.translateCameraOverlaysFromCloud(cloud, current: local))

            XCTAssertEqual(try JSONDecoder().decode([String: [String]].self, from: restored), overlays)
        }
    }

    // MARK: - Shortcuts

    func testShortcutKeepsControlAndSensor() throws {
        for member in [curtain, motion] {
            let shortcuts = [member: PreferencesManager.ShortcutData(keyCode: 5, modifiers: .command)]
            try assertShortcutsSurvive(shortcuts)
        }
    }

    func testShortcutsOnBothSurvive() throws {
        try assertShortcutsSurvive([
            curtain: PreferencesManager.ShortcutData(keyCode: 5, modifiers: .command),
            motion: PreferencesManager.ShortcutData(keyCode: 6, modifiers: .option)
        ])
    }

    private func assertShortcutsSurvive(
        _ shortcuts: [String: PreferencesManager.ShortcutData],
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let local = try JSONEncoder().encode(shortcuts)
        let cloud = try XCTUnwrap(translator.translateShortcutsToCloud(local))

        let restored = try XCTUnwrap(translator.translateShortcutsFromCloud(cloud, current: local))

        XCTAssertEqual(
            try JSONDecoder().decode([String: PreferencesManager.ShortcutData].self, from: restored),
            shortcuts, file: file, line: line)
    }

    // MARK: - Custom icons

    func testCustomIconKeepsControlAndSensor() throws {
        for member in [curtain, motion] {
            try assertIconsSurvive([member: "star"])
        }
    }

    func testCustomIconsOnBothSurvive() throws {
        try assertIconsSurvive([curtain: "star", motion: "bell"])
    }

    private func assertIconsSurvive(
        _ icons: [String: String], file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let local = try JSONEncoder().encode(icons)
        let cloud = try XCTUnwrap(translator.translateItemValuesToCloud(local))

        let restored = try XCTUnwrap(translator.translateItemValuesFromCloud(cloud, current: local))

        XCTAssertEqual(
            try JSONDecoder().decode([String: String].self, from: restored),
            icons, file: file, line: line)
    }
}
