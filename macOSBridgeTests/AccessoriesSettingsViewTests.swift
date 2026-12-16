//
//  AccessoriesSettingsViewTests.swift
//  macOSBridgeTests
//
//  Opening Settings → Home must be cheap: one load, and nothing saved.
//

import XCTest
@testable import macOSBridge

final class AccessoriesSettingsViewTests: XCTestCase {

    private final class CountingView: AccessoriesSettingsView {
        private(set) var rebuilds = 0

        override func rebuild() {
            rebuilds += 1
            super.rebuild()
        }
    }

    private let prefs = PreferencesManager.shared
    private let homeId = UUID()
    private let roomIds = [UUID(), UUID()]
    private let lights = [UUID(), UUID()]
    private var window: NSWindow!

    private var data: MenuData {
        let accessories = zip(roomIds, lights).map { room, light in
            AccessoryData(
                uniqueIdentifier: UUID(),
                name: "Lamp",
                roomIdentifier: room,
                services: [ServiceData(
                    uniqueIdentifier: light,
                    name: "Lamp",
                    serviceType: ServiceTypes.lightbulb,
                    accessoryName: "Lamp",
                    roomIdentifier: room,
                    powerStateId: UUID()
                )],
                isReachable: true
            )
        }
        return MenuData(
            homes: [HomeData(uniqueIdentifier: homeId, name: "Home", isPrimary: true)],
            rooms: zip(roomIds, ["Kitchen", "Office"]).map { RoomData(uniqueIdentifier: $0, name: $1) },
            accessories: accessories,
            scenes: [SceneData(uniqueIdentifier: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, name: "Good night")],
            selectedHomeId: homeId
        )
    }

    override func setUp() {
        super.setUp()
        prefs.currentHomeId = homeId.uuidString
        prefs.addDeviceGroup(DeviceGroup(name: "Everywhere", deviceIds: lights.map(\.uuidString)))
        prefs.addDeviceGroup(DeviceGroup(name: "Kitchen lights", deviceIds: [lights[0].uuidString], roomId: roomIds[0].uuidString))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
    }

    override func tearDown() {
        window = nil
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasSuffix(homeId.uuidString) {
            defaults.removeObject(forKey: key)
        }
        prefs.currentHomeId = nil
        super.tearDown()
    }

    func testOpeningThePaneLoadsOnce() {
        let view = CountingView()
        view.configure(with: data)
        window.contentView?.addSubview(view)

        XCTAssertEqual(view.rebuilds, 1)
    }

    func testNewHomeDataLoadsOnceWhileThePaneIsOpen() {
        let view = CountingView()
        view.configure(with: data)
        window.contentView?.addSubview(view)
        view.configure(with: data)

        XCTAssertEqual(view.rebuilds, 2)
    }

    /// The first open may save the layout it found; after that, opening the
    /// pane has nothing to save. Each save used to rebuild the whole menu.
    func testReopeningThePaneSavesNothing() {
        let first = AccessoriesSettingsView()
        first.configure(with: data)
        window.contentView?.addSubview(first)
        first.removeFromSuperview()

        let unexpected = expectation(forNotification: PreferencesManager.preferencesChangedNotification, object: nil)
        unexpected.isInverted = true
        let second = AccessoriesSettingsView()
        second.configure(with: data)
        window.contentView?.addSubview(second)
        wait(for: [unexpected], timeout: 0.1)
    }
}
