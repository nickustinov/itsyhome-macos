//
//  GroupDevicePickerTests.swift
//  macOSBridgeTests
//
//  Finding and picking devices in the group editor
//

import XCTest
@testable import macOSBridge

final class GroupDevicePickerTests: XCTestCase {

    private let officeId = UUID()
    private let kitchenId = UUID()
    private let lamp2 = UUID()
    private let lamp10 = UUID()
    private let cafeLamp = UUID()
    private let kitchenBlind = UUID()
    private let roomless = UUID()

    private var data: MenuData {
        func accessory(_ id: UUID, _ name: String, room: UUID?, type: String = ServiceTypes.lightbulb) -> AccessoryData {
            TestDataFactory.makeAccessory(name: name, roomId: room, services: [
                TestDataFactory.makeService(id: id, name: name, accessoryName: name, roomId: room, serviceType: type)
            ])
        }
        return TestDataFactory.makeMenuData(
            rooms: [RoomData(uniqueIdentifier: officeId, name: "Office"), RoomData(uniqueIdentifier: kitchenId, name: "Kitchen")],
            accessories: [
                accessory(lamp10, "Lamp 10", room: officeId),
                accessory(lamp2, "Lamp 2", room: officeId),
                accessory(roomless, "Hub light", room: nil),
                accessory(cafeLamp, "Café lamp", room: kitchenId),
                accessory(kitchenBlind, "Blind", room: kitchenId, type: ServiceTypes.windowCovering)
            ]
        )
    }

    private func names(_ picker: GroupDevicePicker) -> [[String]] {
        picker.sections.map { $0.services.map(\.name) }
    }

    private func ids(_ uuids: UUID...) -> [String] {
        uuids.map(\.uuidString)
    }

    // MARK: - The list

    func testDevicesAreSortedByRoomThenNameWithRoomlessOnesLast() {
        let picker = GroupDevicePicker(group: nil, data: data)

        XCTAssertEqual(picker.sections.map(\.roomName), ["Kitchen", "Office", nil])
        XCTAssertEqual(names(picker), [["Blind", "Café lamp"], ["Lamp 2", "Lamp 10"], ["Hub light"]])
    }

    func testTheGroupsRoomComesFirst() {
        var picker = GroupDevicePicker(group: nil, data: data)
        picker.roomId = officeId.uuidString

        XCTAssertEqual(picker.sections.map(\.roomName), ["Office", "Kitchen", nil])
    }

    // MARK: - Search and filter

    func testSearchIgnoresCaseAndAccents() {
        var picker = GroupDevicePicker(group: nil, data: data)
        picker.query = "cafe"

        XCTAssertEqual(names(picker), [["Café lamp"]])
    }

    func testSearchFindsEveryDeviceOfARoom() {
        var picker = GroupDevicePicker(group: nil, data: data)
        picker.query = "kitch"

        XCTAssertEqual(names(picker), [["Blind", "Café lamp"]])
    }

    func testSearchNeedsEveryWordInTheNameOrTheRoom() {
        var picker = GroupDevicePicker(group: nil, data: data)
        picker.query = " lamp  office "
        XCTAssertEqual(names(picker), [["Lamp 2", "Lamp 10"]])

        picker.query = "blind office"
        XCTAssertTrue(picker.sections.isEmpty)
    }

    func testFilterByKind() {
        var picker = GroupDevicePicker(group: nil, data: data)
        picker.filter = .kind("blinds")

        XCTAssertEqual(names(picker), [["Blind"]])
    }

    func testOnlyKindsInTheHomeAreOffered() {
        XCTAssertEqual(GroupDevicePicker(group: nil, data: data).kinds, ["lights", "blinds"])
    }

    func testFilterBySelected() {
        var picker = GroupDevicePicker(group: nil, data: data)
        picker.toggle(lamp2.uuidString)
        picker.filter = .selected

        XCTAssertEqual(names(picker), [["Lamp 2"]])
    }

    // MARK: - Picking

    func testPicksSurviveASearch() {
        var picker = GroupDevicePicker(group: nil, data: data)
        picker.query = "lamp 2"
        picker.toggle(lamp2.uuidString)
        picker.query = "blind"
        picker.toggle(kitchenBlind.uuidString)

        XCTAssertEqual(picker.deviceIds, ids(kitchenBlind, lamp2))
        XCTAssertEqual(picker.selectedCount, 2)
    }

    func testTogglingTwiceUnpicks() {
        var picker = GroupDevicePicker(group: nil, data: data)
        picker.toggle(lamp2.uuidString)
        picker.toggle(lamp2.uuidString)

        XCTAssertFalse(picker.isSelected(lamp2.uuidString))
        XCTAssertTrue(picker.deviceIds.isEmpty)
    }

    func testAGroupKeepsItsOrderWithNewDevicesAfterIt() {
        let group = DeviceGroup(name: "Mix", deviceIds: ids(lamp10, cafeLamp, lamp2))
        var picker = GroupDevicePicker(group: group, data: data)
        picker.toggle(cafeLamp.uuidString)
        picker.toggle(kitchenBlind.uuidString)

        XCTAssertEqual(picker.deviceIds, ids(lamp10, lamp2, kitchenBlind))
    }

    /// A device can be away from the home for a while, such as behind a
    /// bridge that's off. Editing the group must not drop it.
    func testADeviceMissingFromTheHomeStaysInItsGroupButIsNotCounted() {
        let missing = UUID()
        let picker = GroupDevicePicker(group: DeviceGroup(name: "Mix", deviceIds: ids(missing, lamp2)), data: data)

        XCTAssertEqual(picker.deviceIds, ids(missing, lamp2))
        XCTAssertEqual(picker.selectedCount, 1)
    }

    // MARK: - Apple Home groups

    func testAnAppleHomeGroupTakesDevicesFromItsRoomOnly() {
        var picker = GroupDevicePicker(group: nil, data: data)
        picker.toggle(lamp2.uuidString)
        picker.toggle(cafeLamp.uuidString)
        picker.roomId = officeId.uuidString
        picker.isLimitedToRoom = true

        XCTAssertEqual(names(picker), [["Lamp 2", "Lamp 10"]])
        XCTAssertEqual(picker.deviceIds, ids(lamp2))
        XCTAssertEqual(picker.selectedCount, 1)

        // Changing one's mind brings the other rooms' picks back
        picker.isLimitedToRoom = false
        XCTAssertEqual(picker.deviceIds, ids(lamp2, cafeLamp))
    }

    func testEditingAnAppleHomeGroupOffersItsRoomsDevices() {
        var group = DeviceGroup(name: "Ceiling", deviceIds: ids(lamp2), roomId: officeId.uuidString)
        group.isHomeKit = true
        let picker = GroupDevicePicker(group: group, data: data)

        XCTAssertEqual(names(picker), [["Lamp 2", "Lamp 10"]])
        XCTAssertEqual(picker.kinds, ["lights"])
    }
}
