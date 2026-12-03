//
//  CameraGridPinTests.swift
//  macOSBridgeTests
//

import XCTest
@testable import macOSBridge

final class CameraGridPinTests: XCTestCase {

    private let suiteName = "CameraGridPinTests"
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

    func testTheGridStartsUnderTheMenuBarIcon() {
        XCTAssertFalse(CameraGridPin.isPinned(in: defaults))
    }

    func testRemembersThePin() {
        CameraGridPin.setPinned(true, in: defaults)
        XCTAssertTrue(CameraGridPin.isPinned(in: defaults))
        CameraGridPin.setPinned(false, in: defaults)
        XCTAssertFalse(CameraGridPin.isPinned(in: defaults))
    }
}
