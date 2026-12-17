//
//  AutomationSceneRegistryTests.swift
//  macOSBridgeTests
//
//  Scenes that only hold an automation's actions stay out of the lists, on
//  every device
//

import XCTest
@testable import macOSBridge

final class AutomationSceneRegistryTests: XCTestCase {

    private final class Cloud: CloudKeyValueStore {
        var values: [String: Any] = [:]
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) { values[key] = value }
        func synchronize() -> Bool { true }
    }

    private let cloud = Cloud()
    private var suites: [String] = []

    private func device() -> AutomationSceneRegistry {
        let suite = "AutomationSceneRegistryTests-\(UUID().uuidString)"
        suites.append(suite)
        return AutomationSceneRegistry(defaults: UserDefaults(suiteName: suite)!, cloud: cloud)
    }

    override func tearDown() {
        suites.forEach { UserDefaults().removePersistentDomain(forName: $0) }
        super.tearDown()
    }

    /// The id is another one there.
    func testAnotherDeviceKnowsItByName() {
        let mac = device(), phone = device()
        mac.register(id: "mac-1", name: "Evening actions", home: "Home")

        XCTAssertTrue(phone.isRegistered(id: "phone-1", name: "Evening actions", home: "Home"))
        XCTAssertFalse(phone.isRegistered(id: "phone-2", name: "Evening", home: "Home"))
        XCTAssertFalse(phone.isRegistered(id: "phone-3", name: "Evening actions", home: "Cabin"))
    }

    func testARemovedOneIsForgottenEverywhere() {
        let mac = device(), phone = device()
        mac.register(id: "mac-1", name: "Evening actions", home: "Home")
        mac.unregister(id: "mac-1", name: "Evening actions", home: "Home")

        XCTAssertFalse(mac.isRegistered(id: "mac-1", name: "Evening actions", home: "Home"))
        XCTAssertFalse(phone.isRegistered(id: "phone-1", name: "Evening actions", home: "Home"))
    }

    /// Those made before the devices shared the list, or renamed since.
    func testKnownOnesAreShared() {
        let mac = device(), phone = device()
        mac.register(id: "mac-1", name: "Evening actions", home: "Home")
        mac.share([(id: "mac-1", name: "Late actions"), (id: "mac-2", name: "Movie")], home: "Home")

        XCTAssertTrue(phone.isRegistered(id: "phone-1", name: "Late actions", home: "Home"))
        XCTAssertFalse(phone.isRegistered(id: "phone-2", name: "Movie", home: "Home"))
    }
}
