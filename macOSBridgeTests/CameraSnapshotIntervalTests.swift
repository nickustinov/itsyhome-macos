//
//  CameraSnapshotIntervalTests.swift
//  macOSBridgeTests
//

import XCTest
@testable import macOSBridge

final class CameraSnapshotIntervalTests: XCTestCase {

    private let suiteName = "CameraSnapshotIntervalTests"
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testDefaultsToThirtySeconds() {
        XCTAssertEqual(CameraSnapshotInterval.stored(in: defaults), 30)
    }

    func testReadsEveryOption() {
        for option in CameraSnapshotInterval.options {
            defaults.set(option, forKey: CameraSnapshotInterval.key)
            XCTAssertEqual(CameraSnapshotInterval.stored(in: defaults), option)
        }
    }

    func testIgnoresValuesThatAreNotOptions() {
        for value in [-1, 0, 1, 7] {
            defaults.set(value, forKey: CameraSnapshotInterval.key)
            XCTAssertEqual(CameraSnapshotInterval.stored(in: defaults), 30)
        }
    }
}
