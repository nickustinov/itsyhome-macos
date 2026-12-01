//
//  CloudSyncTwoMacsTests.swift
//  macOSBridgeTests
//
//  Two Macs with the same home on one iCloud account. HomeKit gives every item
//  a different id on each, and changes reach iCloud only when sent.
//

import XCTest
@testable import macOSBridge

// MARK: - iCloud

/// Keeps the latest write of every key, as iCloud does.
private final class FakeCloud {
    fileprivate var values: [String: (value: Any?, time: Int)] = [:]
    fileprivate var clock = 0
}

/// One Mac's copy. Writes wait until `send`, others' arrive with `receive`.
private final class FakeStore: CloudKeyValueStore {

    private let cloud: FakeCloud
    private var local: [String: Any] = [:]
    private var unsent: [String: (value: Any?, time: Int)] = [:]

    init(cloud: FakeCloud) {
        self.cloud = cloud
    }

    var unsentKeys: Set<String> { Set(unsent.keys) }

    func object(forKey key: String) -> Any? { local[key] }

    func set(_ value: Any?, forKey key: String) {
        local[key] = value
        cloud.clock += 1
        unsent[key] = (value, cloud.clock)
    }

    func synchronize() -> Bool { true }

    func send() {
        for (key, write) in unsent where write.time > cloud.values[key]?.time ?? 0 {
            cloud.values[key] = write
        }
        unsent = [:]
    }

    func receive() {
        for (key, entry) in cloud.values where unsent[key] == nil {
            local[key] = entry.value
        }
    }
}

// MARK: - Mac

private final class Mac {

    let homeId = "test-home-\(UUID().uuidString)"
    let store: FakeStore
    private let manager: CloudSyncManager
    private let prefs = PreferencesManager.shared

    let office = UUID(), kitchen = UUID(), bedroom = UUID()
    let lamp = UUID(), fan = UUID()
    let scene = UUID()
    let homeKitGroup = UUID()
    var hasFan = true
    var lampName = "Lamp"

    init(cloud: FakeCloud) {
        store = FakeStore(cloud: cloud)
        manager = CloudSyncManager(cloudStore: store)
    }

    var data: MenuData {
        MenuData(
            homes: [],
            rooms: [
                RoomData(uniqueIdentifier: office, name: "Office"),
                RoomData(uniqueIdentifier: kitchen, name: "Kitchen"),
                RoomData(uniqueIdentifier: bedroom, name: "Bedroom")
            ],
            accessories: [accessory(lamp, lampName)] + (hasFan ? [accessory(fan, "Fan")] : []),
            scenes: [SceneData(uniqueIdentifier: scene, name: "Night")],
            selectedHomeId: nil,
            serviceGroups: [ServiceGroupData(uniqueIdentifier: homeKitGroup, name: "Ceiling", serviceIds: [lamp.uuidString, fan.uuidString])]
        )
    }

    private func accessory(_ id: UUID, _ name: String) -> AccessoryData {
        TestDataFactory.makeAccessory(name: name, roomId: office, services: [
            TestDataFactory.makeService(id: id, name: name, accessoryName: name, roomId: office)
        ])
    }

    @discardableResult
    func use<T>(_ body: (PreferencesManager) -> T) -> T {
        prefs.currentHomeId = homeId
        prefs.currentHomeName = "Home"
        return body(prefs)
    }

    /// Starts the app: names load, then iCloud is read.
    func launch() {
        use { _ in manager.updateMenuData(data) }
        receive()
    }

    /// The next launch after a rename in the Home app.
    func launchAfterRename() {
        launch()
        use { _ in manager.uploadChanges(afterRename: true) }
        store.send()
    }

    /// Gets what the other Mac has sent.
    func receive() {
        store.receive()
        use { _ in manager.pullFromCloudStore() }
    }

    /// Changes something here; `send` controls when iCloud gets it.
    func change(send: Bool = true, _ body: (PreferencesManager) -> Void) {
        use { prefs in
            body(prefs)
            manager.uploadChanges()
        }
        if send { store.send() }
    }

    func cleanUp() {
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasSuffix(homeId) {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: What the user sees

    var favourites: [String] { use { $0.orderedFavouriteIds.map(name) } }
    var hidden: Set<String> { use { Set($0.hiddenServiceIds.map(name)) } }
    var pins: Set<String> { use { Set($0.pinnedItemIds.map(name)) } }
    var stars: Set<String> { use { Set($0.favouriteGroupIds.map(name)) } }

    var layout: [String] {
        use { prefs in
            prefs.reconciledMenuLayout(roomIds: data.rooms.map(\.uniqueIdentifier)).map {
                $0.hasPrefix(PreferencesManager.dividerPrefix) ? "---" : name($0)
            }
        }
    }

    var rooms: [String] { layout.filter { ["Office", "Kitchen", "Bedroom"].contains($0) } }

    /// Ids as names, so both Macs can be compared.
    private func name(_ id: String) -> String {
        [office: "Office", kitchen: "Kitchen", bedroom: "Bedroom", lamp: "Lamp", fan: "Fan", scene: "Night", homeKitGroup: "Ceiling"]
            .reduce(id) { $0.replacingOccurrences(of: $1.key.uuidString, with: $1.value) }
    }
}

// MARK: - Tests

final class CloudSyncTwoMacsTests: XCTestCase {

    private var a: Mac!
    private var b: Mac!

    override func setUp() {
        super.setUp()
        let cloud = FakeCloud()
        a = Mac(cloud: cloud)
        b = Mac(cloud: cloud)
        a.launch()
        b.launch()
    }

    override func tearDown() {
        a.cleanUp()
        b.cleanUp()
        PreferencesManager.shared.currentHomeId = nil
        PreferencesManager.shared.currentHomeName = nil
        UserDefaults.standard.removeObject(forKey: "cloudSyncLastTimestamp")
        super.tearDown()
    }

    func testFavouriteArrives() {
        a.change { $0.toggleFavourite(serviceId: self.a.lamp.uuidString) }
        b.receive()

        XCTAssertEqual(b.favourites, ["Lamp"])
    }

    // MARK: - Emptied lists

    func testLastRemovedFavouriteGoesOnTheOtherMacToo() {
        a.change { $0.toggleFavourite(serviceId: self.a.lamp.uuidString) }
        b.receive()
        a.change { $0.toggleFavourite(serviceId: self.a.lamp.uuidString) }
        b.receive()

        XCTAssertEqual(b.favourites, [])
    }

    func testLastRemovedFavouriteDoesNotComeBack() {
        a.change { $0.toggleFavourite(serviceId: self.a.lamp.uuidString) }
        b.receive()
        a.change { $0.toggleFavourite(serviceId: self.a.lamp.uuidString) }
        b.receive()
        b.change { $0.toggleHidden(serviceId: self.b.fan.uuidString) }
        a.receive()

        XCTAssertEqual(a.favourites, [])
        XCTAssertEqual(a.hidden, ["Fan"])
    }

    func testMacThatNeverHadFavouritesDoesNotEmptyTheOther() {
        b.use { $0.toggleFavourite(serviceId: self.b.lamp.uuidString) }  // Not sent yet
        a.change { $0.toggleHidden(serviceId: self.a.fan.uuidString) }
        b.receive()

        XCTAssertEqual(b.favourites, ["Lamp"])
    }

    // MARK: - A Mac that is behind

    func testMacBehindDoesNotOverwriteWhatItDidNotChange() {
        a.change { $0.toggleFavourite(serviceId: self.a.lamp.uuidString) }
        b.receive()
        a.change { $0.toggleFavourite(serviceId: self.a.fan.uuidString) }
        // B hasn't received that yet
        b.change { $0.toggleHidden(serviceId: self.b.fan.uuidString) }
        a.receive()
        b.receive()

        for mac in [a!, b!] {
            XCTAssertEqual(mac.favourites, ["Lamp", "Fan"])
            XCTAssertEqual(mac.hidden, ["Fan"])
        }
    }

    func testSendsOnlyWhatChanged() {
        a.change { $0.toggleFavourite(serviceId: self.a.lamp.uuidString) }
        a.change(send: false) { $0.toggleHidden(serviceId: self.a.fan.uuidString) }

        XCTAssertEqual(a.store.unsentKeys, ["hiddenServiceIds_Home"])
    }

    func testSendsNothingWhenNothingChanged() {
        a.change { prefs in
            prefs.toggleFavourite(serviceId: self.a.lamp.uuidString)
            prefs.setCustomIcon("star", for: self.a.lamp.uuidString)
            prefs.setCustomIcon("moon", for: self.a.fan.uuidString)
            prefs.addDeviceGroup(DeviceGroup(id: "g1", name: "Own", deviceIds: [self.a.lamp.uuidString]))
        }
        b.receive()
        a.change(send: false) { _ in }
        b.change(send: false) { _ in }

        XCTAssertEqual(a.store.unsentKeys, [])
        XCTAssertEqual(b.store.unsentKeys, [], "What it just received must not go back")
    }

    func testMacThatDoesNotKnowAnItemKeepsItInTheCloud() {
        b.hasFan = false
        b.launch()
        a.change { $0.orderedFavouriteIds = [self.a.lamp.uuidString, self.a.fan.uuidString] }
        b.receive()
        XCTAssertEqual(b.favourites, ["Lamp"])

        b.change { $0.toggleHidden(serviceId: self.b.lamp.uuidString) }
        a.receive()

        XCTAssertEqual(a.favourites, ["Lamp", "Fan"])
        XCTAssertEqual(a.hidden, ["Lamp"])
    }

    // MARK: - Renames

    func testNewMacGetsAFavouriteRenamedBefore() {
        a.change { $0.toggleFavourite(serviceId: self.a.lamp.uuidString) }
        a.lampName = "Reading lamp"
        a.launchAfterRename()
        // B has never seen the old name
        b.cleanUp()
        b.lampName = "Reading lamp"
        b.launch()

        XCTAssertEqual(a.favourites, ["Lamp"])
        XCTAssertEqual(b.favourites, ["Lamp"])
    }

    func testRenameDoesNotDropWhatThisMacDoesNotKnow() {
        a.change { $0.orderedFavouriteIds = [self.a.lamp.uuidString, self.a.fan.uuidString] }
        b.hasFan = false
        b.launch()
        b.lampName = "Reading lamp"
        b.launchAfterRename()
        a.receive()

        XCTAssertEqual(a.favourites, ["Lamp", "Fan"])
    }

    // MARK: - Room order

    private func saveLayouts() {
        for mac in [a!, b!] {
            mac.use { _ = $0.normalizeMenuLayout(roomIds: mac.data.rooms.map(\.uniqueIdentifier)) }
        }
    }

    func testRoomOrderArrives() {
        saveLayouts()
        a.change { prefs in
            var layout = prefs.menuLayout.filter { $0 != self.a.bedroom.uuidString }
            layout.insert(self.a.bedroom.uuidString, at: layout.firstIndex(of: self.a.office.uuidString)!)
            prefs.menuLayout = layout
        }
        b.receive()

        XCTAssertEqual(a.rooms, ["Bedroom", "Office", "Kitchen"])
        XCTAssertEqual(b.rooms, a.rooms)
    }

    func testReceivedRoomOrderIsNotUndoneBySettings() {
        saveLayouts()
        a.change { prefs in
            prefs.menuLayout = prefs.menuLayout.filter { $0 != self.a.office.uuidString } + [self.a.office.uuidString]
        }
        b.receive()
        b.change { _ = $0.normalizeMenuLayout(roomIds: self.b.data.rooms.map(\.uniqueIdentifier)) }
        a.receive()

        XCTAssertEqual(a.rooms, ["Kitchen", "Bedroom", "Office"])
        XCTAssertEqual(b.rooms, a.rooms)
    }

    func testRoomOrderLeavesTheRestOfTheMenuInPlace() {
        saveLayouts()
        let before = b.layout
        a.change { $0.menuLayout = $0.menuLayout.reversed() }
        b.receive()

        let isRoom: (String) -> Bool = { ["Office", "Kitchen", "Bedroom"].contains($0) }
        XCTAssertEqual(b.layout.map { isRoom($0) ? "room" : $0 }, before.map { isRoom($0) ? "room" : $0 })
        XCTAssertEqual(b.rooms, ["Bedroom", "Kitchen", "Office"])
    }

    // MARK: - Pins

    func testEveryKindOfPinArrives() {
        a.change { prefs in
            prefs.togglePinned(serviceId: self.a.lamp.uuidString)
            prefs.togglePinnedRoom(roomId: self.a.office.uuidString)
            prefs.togglePinnedScene(sceneId: self.a.scene.uuidString)
            prefs.togglePinnedScenesSection()
            prefs.togglePinnedGroup(groupId: "g1")
            prefs.togglePinnedGroup(groupId: HomeKitGroups.id(for: self.a.homeKitGroup.uuidString))
            prefs.togglePinnedGroup(groupId: AutoGroups.homeGroupId(forKey: "lights"))
            prefs.togglePinnedGroup(groupId: AutoGroups.roomGroupId(forKey: "lights", roomId: self.a.office.uuidString))
        }
        b.receive()

        XCTAssertEqual(b.pins, [
            "Lamp", "room:Office", "scene:Night", "scenesSection", "group:g1", "group:homekit:Ceiling",
            "group:autogroup:home:lights", "group:autogroup:room:Office:lights"
        ])
        XCTAssertEqual(b.pins, a.pins)
    }

    func testUnpinArrives() {
        a.change { $0.togglePinned(serviceId: self.a.lamp.uuidString) }
        b.receive()
        a.change { $0.togglePinned(serviceId: self.a.lamp.uuidString) }
        b.receive()

        XCTAssertEqual(b.pins, [])
    }

    // MARK: - Lists that start to sync in 3.4.0

    func testPinsAndStarsEachMacAlreadyHadAreJoined() {
        a.use { prefs in
            prefs.togglePinned(serviceId: self.a.lamp.uuidString)
            prefs.toggleFavouriteGroup(groupId: "g1")
        }
        b.use { prefs in
            prefs.togglePinned(serviceId: self.b.fan.uuidString)
            prefs.toggleFavouriteGroup(groupId: "g2")
        }
        a.change { _ in }
        b.receive()
        b.change { _ in }
        a.receive()

        for mac in [a!, b!] {
            XCTAssertEqual(mac.pins, ["Lamp", "Fan"])
            XCTAssertEqual(mac.stars, ["g1", "g2"])
        }
    }

    func testJoinedOnlyOnce() {
        a.change { $0.togglePinned(serviceId: self.a.lamp.uuidString) }
        b.receive()
        b.change { $0.togglePinned(serviceId: self.b.fan.uuidString) }
        a.receive()
        a.change { $0.togglePinned(serviceId: self.a.lamp.uuidString) }
        b.receive()

        XCTAssertEqual(b.pins, ["Fan"], "An unpin after that is an unpin")
    }
}
