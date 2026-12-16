//
//  SystemPromptTrackerTests.swift
//  macOSBridgeTests
//
//  Settings come back after macOS asked for a permission
//

import XCTest
@testable import macOSBridge

final class SystemPromptTrackerTests: XCTestCase {

    private let itsyhome = "com.nickustinov.itsyhome"
    private let prompt = SystemPromptTracker.promptBundleId
    private let terminal = "com.googlecode.iterm2"

    /// Feeds the apps that come to the front, and returns which of them should
    /// have been Itsyhome.
    private func returns(_ apps: [String?]) -> [Int] {
        var tracker = SystemPromptTracker(ownBundleId: itsyhome)
        return apps.indices.filter { tracker.appActivated(apps[$0]) }
    }

    func testItsyhomeReturnsWhenAnotherAppTakesOverAfterItsPrompt() {
        XCTAssertEqual(returns([terminal, itsyhome, prompt, terminal]), [3])
    }

    func testItReturnsOnlyOnce() {
        XCTAssertEqual(returns([itsyhome, prompt, terminal, itsyhome, terminal]), [2])
    }

    func testSwitchingAppsIsLeftAlone() {
        XCTAssertEqual(returns([itsyhome, terminal, itsyhome, nil, terminal]), [])
    }

    /// Another app's permission question is none of Itsyhome's business.
    func testAPromptOverAnotherAppIsLeftAlone() {
        XCTAssertEqual(returns([itsyhome, terminal, prompt, terminal]), [])
    }

    func testNothingToDoWhenItsyhomeIsBackByItself() {
        XCTAssertEqual(returns([itsyhome, prompt, itsyhome, terminal]), [])
    }
}
