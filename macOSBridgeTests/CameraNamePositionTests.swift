//
//  CameraNamePositionTests.swift
//  macOSBridgeTests
//

import XCTest
@testable import macOSBridge

final class CameraNamePositionTests: XCTestCase {

    private let suiteName = "CameraNamePositionTests"
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        UserDefaults.standard.removeObject(forKey: CameraNamePosition.key)
        super.tearDown()
    }

    func testDefaultsToTopLeft() {
        XCTAssertEqual(CameraNamePosition.stored(in: defaults), .topLeft)
    }

    func testReadsEveryPosition() {
        for position in CameraNamePosition.allCases {
            defaults.set(position.rawValue, forKey: CameraNamePosition.key)
            XCTAssertEqual(CameraNamePosition.stored(in: defaults), position)
        }
    }

    func testIgnoresValuesThatAreNotPositions() {
        for value in ["", "middle", "TopLeft"] {
            defaults.set(value, forKey: CameraNamePosition.key)
            XCTAssertEqual(CameraNamePosition.stored(in: defaults), .topLeft)
        }
        defaults.set(3, forKey: CameraNamePosition.key)
        XCTAssertEqual(CameraNamePosition.stored(in: defaults), .topLeft)
    }

    func testOffersFourCornersAndHidden() {
        XCTAssertEqual(CameraNamePosition.allCases, [.topLeft, .topRight, .bottomLeft, .bottomRight, .hidden])
    }

    func testOnlyHiddenHidesTheName() {
        for position in CameraNamePosition.allCases {
            XCTAssertEqual(position.showsName, position != .hidden)
        }
    }

    // MARK: - Settings

    func testSettingIsWhatThePanelReads() {
        for position in CameraNamePosition.allCases {
            PreferencesManager.shared.cameraNamePosition = position
            XCTAssertEqual(PreferencesManager.shared.cameraNamePosition, position)
            XCTAssertEqual(CameraNamePosition.stored(), position)
        }
    }

    func testChangingTheSettingTellsTheOpenPanel() {
        let changed = expectation(forNotification: PreferencesManager.preferencesChangedNotification, object: nil)
        PreferencesManager.shared.cameraNamePosition = .bottomRight
        wait(for: [changed], timeout: 1)
    }
}
