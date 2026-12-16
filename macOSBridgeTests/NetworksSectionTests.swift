//
//  NetworksSectionTests.swift
//  macOSBridgeTests
//
//  Settings → Networks keeps its rules in view while auto-switching is off
//

import XCTest
@testable import macOSBridge

final class NetworksSectionTests: XCTestCase {

    private let prefs = PreferencesManager.shared
    private var wasEnabled = false
    private var wasPro = false

    override func setUp() {
        super.setUp()
        wasEnabled = prefs.networkAutoSwitchEnabled
        wasPro = ProStatusCache.shared.isPro
        ProStatusCache.shared.isPro = true
    }

    override func tearDown() {
        prefs.networkAutoSwitchEnabled = wasEnabled
        ProStatusCache.shared.isPro = wasPro
        super.tearDown()
    }

    func testRulesStayWhileAutoSwitchingIsOff() {
        for isOn in [true, false] {
            prefs.networkAutoSwitchEnabled = isOn
            let section = NetworksSection()

            XCTAssertFalse(section.rulesCard.isHidden)
            XCTAssertEqual(section.addRuleButton.isEnabled, isOn)
        }
    }

    /// The location permission is only needed once it's on.
    func testAMissingPermissionIsOnlyMentionedWhileOn() {
        prefs.networkAutoSwitchEnabled = false
        let section = NetworksSection()

        XCTAssertTrue(section.permissionDeniedCard.isHidden)
        XCTAssertFalse(section.currentNetworkCard.isHidden)
    }
}
