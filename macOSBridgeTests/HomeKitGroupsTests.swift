//
//  HomeKitGroupsTests.swift
//  macOSBridgeTests
//
//  Apple Home's own groups, shown next to Itsyhome's
//

import XCTest
@testable import macOSBridge

final class HomeKitGroupsTests: XCTestCase {

    private let prefs = PreferencesManager.shared
    private let testHomeId = "test-home-\(UUID().uuidString)"
    private let officeId = UUID()
    private let kitchenId = UUID()
    private let lampA = UUID()
    private let lampB = UUID()
    private let blind = UUID()
    private let groupUUID = UUID()

    private var groupId: String { HomeKitGroups.id(for: groupUUID.uuidString) }

    override func setUp() {
        super.setUp()
        prefs.currentHomeId = testHomeId
    }

    override func tearDown() {
        for key in ["hiddenHomeKitGroupIds", "homeKitGroupOptions", "deviceGroups"] {
            UserDefaults.standard.removeObject(forKey: "\(key)_\(testHomeId)")
        }
        prefs.currentHomeId = nil
        super.tearDown()
    }

    private func makeData(members: [UUID], name: String = "Ceiling") -> MenuData {
        func accessory(_ id: UUID, _ name: String, room: UUID?, type: String = ServiceTypes.lightbulb) -> AccessoryData {
            TestDataFactory.makeAccessory(name: name, roomId: room, services: [
                TestDataFactory.makeService(id: id, name: name, accessoryName: name, roomId: room, serviceType: type)
            ])
        }
        return MenuData(
            homes: [],
            rooms: [RoomData(uniqueIdentifier: officeId, name: "Office"), RoomData(uniqueIdentifier: kitchenId, name: "Kitchen")],
            accessories: [
                accessory(lampA, "Lamp A", room: officeId),
                accessory(lampB, "Lamp B", room: officeId),
                accessory(blind, "Blind", room: kitchenId, type: ServiceTypes.windowCovering)
            ],
            scenes: [],
            selectedHomeId: nil,
            serviceGroups: [ServiceGroupData(uniqueIdentifier: groupUUID, name: name, serviceIds: members.map(\.uuidString))]
        )
    }

    // MARK: - Building groups

    func testGroupTakesItsNameMembersAndRoomFromHomeKit() throws {
        let group = try XCTUnwrap(HomeKitGroups.groups(in: makeData(members: [lampA, lampB]), options: [:]).first)

        XCTAssertEqual(group.id, groupId)
        XCTAssertEqual(group.name, "Ceiling")
        XCTAssertEqual(group.deviceIds, [lampA.uuidString, lampB.uuidString])
        XCTAssertEqual(group.roomId, officeId.uuidString)
        XCTAssertTrue(group.isHomeKit)
    }

    func testGroupFoldsIntoASubmenuWithASwitch() throws {
        let group = try XCTUnwrap(HomeKitGroups.groups(in: makeData(members: [lampA, lampB]), options: [:]).first)

        XCTAssertTrue(group.showAsSubmenu)
        XCTAssertTrue(group.showGroupSwitch)
    }

    func testGroupAcrossRoomsHasNoRoom() {
        XCTAssertNil(HomeKitGroups.groups(in: makeData(members: [lampA, blind]), options: [:]).first?.roomId)
    }

    func testLeavesOutMembersItsyhomeDoesNotShow() {
        let groups = HomeKitGroups.groups(in: makeData(members: [lampA, UUID()]), options: [:])

        XCTAssertEqual(groups.first?.deviceIds, [lampA.uuidString])
    }

    func testLeavesOutGroupWithNothingToShow() {
        XCTAssertTrue(HomeKitGroups.groups(in: makeData(members: [UUID()]), options: [:]).isEmpty)
        XCTAssertTrue(HomeKitGroups.groups(in: makeData(members: []), options: [:]).isEmpty)
    }

    func testOptionsSetDisplayAndMemberOrder() throws {
        let options = HomeKitGroups.Options(showGroupSwitch: true, showAsSubmenu: false, memberOrder: [lampB.uuidString])

        let group = try XCTUnwrap(HomeKitGroups.groups(in: makeData(members: [lampA, lampB]), options: [groupId: options]).first)

        XCTAssertFalse(group.showAsSubmenu)
        XCTAssertEqual(group.deviceIds, [lampB.uuidString, lampA.uuidString], "Members without a saved place follow in HomeKit's order")
    }

    // MARK: - Ids

    func testIdsRoundTrip() {
        XCTAssertEqual(HomeKitGroups.homeKitId(of: groupId), groupUUID)
        XCTAssertTrue(HomeKitGroups.isHomeKitGroupId(groupId))
        XCTAssertFalse(HomeKitGroups.isHomeKitGroupId(UUID().uuidString))
        XCTAssertNil(HomeKitGroups.homeKitId(of: UUID().uuidString))
    }

    // MARK: - Folding

    func testOnlyHomeKitGroupsFoldTheirMembers() {
        let own = DeviceGroup(name: "Own", deviceIds: [blind.uuidString])
        let homeKit = HomeKitGroups.groups(in: makeData(members: [lampA, lampB]), options: [:])

        XCTAssertEqual(HomeKitGroups.foldedServiceIds(in: homeKit + [own]), [lampA.uuidString, lampB.uuidString])
    }

    // MARK: - Editing

    func testMemberChangesCompareWithWhatWasShown() {
        let changes = HomeKitGroups.memberChanges(from: ["a", "b"], to: ["b", "c"])

        XCTAssertEqual(changes.added, ["c"])
        XCTAssertEqual(changes.removed, ["a"])
    }

    // MARK: - Preferences

    func testLeavesOutGroupWithTheSameDevicesAsAnOwnGroup() {
        prefs.addDeviceGroup(DeviceGroup(name: "Own", deviceIds: [lampB.uuidString, lampA.uuidString]))
        let data = makeData(members: [lampA, lampB])

        XCTAssertEqual(prefs.allGroups(in: data).map(\.name), ["Own"])
        XCTAssertTrue(prefs.homeKitGroups(in: data).isEmpty)
    }

    func testOwnGroupsMissingDevicesDoNotHideADuplicate() {
        prefs.addDeviceGroup(DeviceGroup(name: "Own", deviceIds: [lampA.uuidString, lampB.uuidString, UUID().uuidString]))

        XCTAssertEqual(prefs.allGroups(in: makeData(members: [lampA, lampB])).map(\.name), ["Own"])
    }

    func testKeepsGroupThatOnlyOverlapsAnOwnGroup() {
        prefs.addDeviceGroup(DeviceGroup(name: "Own", deviceIds: [lampA.uuidString, blind.uuidString]))
        prefs.addDeviceGroup(DeviceGroup(name: "One lamp", deviceIds: [lampA.uuidString]))

        XCTAssertEqual(prefs.allGroups(in: makeData(members: [lampA, lampB])).map(\.name), ["Own", "One lamp", "Ceiling"])
    }

    func testGroupShowsOnceItsOwnDuplicateIsDeleted() {
        prefs.addDeviceGroup(DeviceGroup(id: "g1", name: "Own", deviceIds: [lampA.uuidString]))
        prefs.deleteDeviceGroup(id: "g1")

        XCTAssertEqual(prefs.allGroups(in: makeData(members: [lampA])).map(\.name), ["Ceiling"])
    }

    func testAllGroupsPutsOwnGroupsFirstAndLeavesOutHiddenOnes() {
        prefs.addDeviceGroup(DeviceGroup(name: "Own"))
        let data = makeData(members: [lampA, lampB])
        XCTAssertEqual(prefs.allGroups(in: data).map(\.name), ["Own", "Ceiling"])

        prefs.toggleHomeKitGroupHidden(id: groupId)
        XCTAssertEqual(prefs.allGroups(in: data).map(\.name), ["Own"])
        XCTAssertEqual(prefs.homeKitGroups(in: data).map(\.name), ["Ceiling"], "Settings still lists it")
    }

    func testOptionsPersist() {
        prefs.setHomeKitGroupOptions(.init(showGroupSwitch: false, showAsSubmenu: true, memberOrder: []), for: groupId)

        XCTAssertEqual(prefs.allGroups(in: makeData(members: [lampA])).first?.showGroupSwitch, false)
    }

    func testOwnGroupsAreStoredWithoutTheHomeKitFlag() throws {
        let data = try JSONEncoder().encode(DeviceGroup(name: "Own"))

        XCTAssertFalse(try JSONDecoder().decode(DeviceGroup.self, from: data).isHomeKit)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("isHomeKit"))
    }

    // MARK: - Names in webhooks and links

    private func resolvedIds(_ query: String, own: [DeviceGroup], data: MenuData) -> [String]? {
        let groups = own + HomeKitGroups.groups(in: data, options: [:])
        guard case .services(let services) = DeviceResolver.resolve(query, in: data, groups: groups) else { return nil }
        return services.map(\.uniqueIdentifier)
    }

    func testGroupPrefixFindsHomeKitGroup() {
        let data = makeData(members: [lampA, lampB])

        XCTAssertEqual(resolvedIds("group.Ceiling", own: [], data: data), [lampA.uuidString, lampB.uuidString])
        XCTAssertEqual(resolvedIds("Office/group.Ceiling", own: [], data: data), [lampA.uuidString, lampB.uuidString])
    }

    func testOwnGroupWinsOverHomeKitGroupOfTheSameName() {
        let own = DeviceGroup(name: "Ceiling", deviceIds: [blind.uuidString])
        let data = makeData(members: [lampA, lampB])

        XCTAssertEqual(resolvedIds("group.Ceiling", own: [own], data: data), [blind.uuidString])
        XCTAssertEqual(resolvedIds("Office/group.Ceiling", own: [own], data: data), [blind.uuidString])
    }

    func testHomeKitGroupDoesNotMakeAPartialNameAmbiguous() {
        let own = DeviceGroup(name: "Ceiling lights", deviceIds: [blind.uuidString])

        XCTAssertEqual(resolvedIds("group.ceil", own: [own], data: makeData(members: [lampA])), [blind.uuidString])
    }

    func testBareNameStillMeansTheDevice() {
        let data = makeData(members: [lampA, lampB], name: "Lamp A")

        XCTAssertEqual(resolvedIds("Lamp A", own: [], data: data), [lampA.uuidString])
    }
}
