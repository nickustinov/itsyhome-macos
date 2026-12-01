//
//  FavouriteGroupsTests.swift
//  macOSBridgeTests
//
//  Starred groups in Favourites
//

import XCTest
@testable import macOSBridge

final class FavouriteGroupsTests: CloudSyncTranslatorTestCase {

    private let prefs = PreferencesManager.shared
    private let testHomeId = "test-home-\(UUID().uuidString)"
    private let homeKitUUID = UUID()

    private var homeKitId: String { HomeKitGroups.id(for: homeKitUUID.uuidString) }

    override func setUp() {
        super.setUp()
        prefs.currentHomeId = testHomeId
    }

    override func tearDown() {
        for key in ["orderedFavouriteIds", "favouriteGroupIds", "shortcuts", "deviceGroups", "hiddenHomeKitGroupIds"] {
            UserDefaults.standard.removeObject(forKey: "\(key)_\(testHomeId)")
        }
        prefs.currentHomeId = nil
        super.tearDown()
    }

    private func makeData(groupName: String = "Ceiling") -> MenuData {
        let lamp = UUID()
        let service = makeService(id: lamp, name: "Lamp", accessoryName: "Lamp", roomId: nil)
        return MenuData(
            homes: [], rooms: [],
            accessories: [makeAccessory(name: "Lamp", roomId: nil, services: [service])],
            scenes: [], selectedHomeId: nil,
            serviceGroups: [ServiceGroupData(uniqueIdentifier: homeKitUUID, name: groupName, serviceIds: [lamp.uuidString])]
        )
    }

    // MARK: - Ids

    func testFavouriteIdRoundTrips() {
        XCTAssertEqual(FavouriteGroups.groupId(fromFavourite: FavouriteGroups.favouriteId(for: "g1")), "g1")
        XCTAssertEqual(FavouriteGroups.groupId(fromFavourite: FavouriteGroups.favouriteId(for: homeKitId)), homeKitId)
        XCTAssertNil(FavouriteGroups.groupId(fromFavourite: UUID().uuidString))
    }

    func testStarUsesTheFavouriteId() {
        prefs.toggleFavouriteGroup(groupId: "g1")

        XCTAssertEqual(prefs.orderedFavouriteIds, [FavouriteGroups.favouriteId(for: "g1")])
    }

    // MARK: - Groups Favourites can show

    func testStarredGroupShowsEvenWhenHiddenInItsRoom() {
        prefs.addDeviceGroup(DeviceGroup(id: "g1", name: "Own"))
        prefs.toggleHomeKitGroupHidden(id: homeKitId)

        XCTAssertEqual(prefs.groupsIncludingHidden(in: makeData()).map(\.id), ["g1", homeKitId])
    }

    // MARK: - Keeping the list and the stars in step

    func testStarMissingFromTheListComesBackAtTheEnd() {
        prefs.favouriteGroupIds = ["g1"]
        prefs.orderedFavouriteIds = ["lamp"]

        XCTAssertTrue(prefs.restoreFavouriteGroups())
        XCTAssertEqual(prefs.orderedFavouriteIds, ["lamp", FavouriteGroups.favouriteId(for: "g1")])
    }

    func testListEntryWithoutAStarGoes() {
        prefs.orderedFavouriteIds = [FavouriteGroups.favouriteId(for: "g1"), "lamp"]

        XCTAssertTrue(prefs.restoreFavouriteGroups())
        XCTAssertEqual(prefs.orderedFavouriteIds, ["lamp"])
    }

    func testListInStepIsLeftAlone() {
        prefs.toggleFavouriteGroup(groupId: "g1")
        prefs.addFavourite(id: "lamp")

        XCTAssertFalse(prefs.restoreFavouriteGroups())
        XCTAssertEqual(prefs.orderedFavouriteIds, [FavouriteGroups.favouriteId(for: "g1"), "lamp"])
    }

    // MARK: - Shortcuts

    func testShortcutSetOnAStarredGroupMovesToTheGroup() {
        let shortcut = PreferencesManager.ShortcutData(keyCode: 5, modifiers: .command)
        prefs.setShortcut(shortcut, for: FavouriteGroups.favouriteId(for: "g1"))

        prefs.moveFavouriteGroupShortcuts()

        XCTAssertEqual(prefs.shortcuts, ["g1": shortcut])
    }

    func testGroupsOwnShortcutWins() {
        let own = PreferencesManager.ShortcutData(keyCode: 5, modifiers: .command)
        prefs.setShortcut(own, for: "g1")
        prefs.setShortcut(PreferencesManager.ShortcutData(keyCode: 6, modifiers: .option), for: FavouriteGroups.favouriteId(for: "g1"))

        prefs.moveFavouriteGroupShortcuts()

        XCTAssertEqual(prefs.shortcuts, ["g1": own])
    }

    // MARK: - Sync

    func testListKeepsStarredGroupsAndTheirPlace() throws {
        translator.updateMenuData(makeData())
        let lampId = try XCTUnwrap(translator.serviceIdToStable.keys.first)
        let ids = [FavouriteGroups.favouriteId(for: "g1"), lampId, FavouriteGroups.favouriteId(for: homeKitId)]

        let cloud = translator.translateIdsToStable(ids, type: .service)

        XCTAssertFalse(cloud.joined().contains(homeKitUUID.uuidString), "HomeKit's id differs on every Mac")
        XCTAssertEqual(translator.translateStableToIds(cloud, type: .service), ids)
    }

    func testStarsSyncByGroup() {
        translator.updateMenuData(makeData())

        let cloud = translator.translateIdsToStable(["g1", homeKitId], type: .group)

        XCTAssertEqual(translator.translateStableToIds(cloud, type: .group), ["g1", homeKitId])
    }

    func testHomeKitGroupGoneFromTheHomeIsDropped() {
        translator.updateMenuData(makeData())
        let cloud = translator.translateIdsToStable([homeKitId], type: .group)
        translator.updateMenuData(makeMenuData())

        XCTAssertTrue(translator.translateStableToIds(cloud, type: .group).isEmpty)
    }

    func testStarSurvivesAHomeKitGroupRename() {
        translator.updateMenuData(makeData())
        _ = translator.learnNames()
        let cloud = translator.translateIdsToStable([homeKitId], type: .group)
        translator.updateMenuData(makeData(groupName: "Spots"))
        _ = translator.learnNames()

        XCTAssertEqual(translator.translateStableToIds(cloud, type: .group), [homeKitId])
    }
}
