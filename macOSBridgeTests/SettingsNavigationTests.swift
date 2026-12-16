//
//  SettingsNavigationTests.swift
//  macOSBridgeTests
//

import XCTest
@testable import macOSBridge

final class SettingsNavigationHistoryTests: XCTestCase {

    func testStartsWithNowhereToGo() {
        let history = SettingsNavigationHistory(current: .general)

        XCTAssertEqual(history.current, .general)
        XCTAssertFalse(history.canGoBack)
        XCTAssertFalse(history.canGoForward)
    }

    func testGoesBackAndForwardThroughVisitedSections() {
        var history = SettingsNavigationHistory(current: .general)
        history.visit(.cameras)
        history.visit(.about)

        history.goBack()
        XCTAssertEqual(history.current, .cameras)
        XCTAssertTrue(history.canGoForward)

        history.goBack()
        XCTAssertEqual(history.current, .general)
        XCTAssertFalse(history.canGoBack)

        history.goForward()
        history.goForward()
        XCTAssertEqual(history.current, .about)
        XCTAssertFalse(history.canGoForward)
    }

    func testVisitingASectionDropsTheForwardTrail() {
        var history = SettingsNavigationHistory(current: .general)
        history.visit(.cameras)
        history.goBack()
        history.visit(.networks)

        XCTAssertFalse(history.canGoForward)
        history.goBack()
        XCTAssertEqual(history.current, .general)
    }

    func testVisitingTheSameSectionIsNotAStep() {
        var history = SettingsNavigationHistory(current: .general)
        history.visit(.general)

        XCTAssertFalse(history.canGoBack)
    }

    func testGoingNowhereStaysPut() {
        var history = SettingsNavigationHistory(current: .general)
        history.goBack()
        history.goForward()

        XCTAssertEqual(history.current, .general)
    }
}

final class SettingsSectionTests: XCTestCase {

    func testHomeKitHidesTheHomeAssistantSection() {
        let sections = SettingsSection.groups(for: .homeKit).flatMap { $0 }

        XCTAssertFalse(sections.contains(.homeAssistant))
        XCTAssertTrue(sections.contains(.homeKitBridge))
    }

    func testHomeAssistantHidesTheHomeKitBridge() {
        let sections = SettingsSection.groups(for: .homeAssistant).flatMap { $0 }

        XCTAssertTrue(sections.contains(.homeAssistant))
        XCTAssertFalse(sections.contains(.homeKitBridge))
    }

    /// Setup, then what you see, then integrations, then the rest.
    func testSectionsAreGroupedByPurpose() {
        XCTAssertEqual(SettingsSection.groups(for: .homeAssistant), [
            [.general, .homeAssistant, .networks],
            [.accessories, .menu, .cameras],
            [.deeplinks, .webhooks],
            [.itsyhomeIOS, .itsytv, .about]
        ])
    }

    func testEverySectionIsInTheSidebarExactlyOnce() {
        let shown = SettingsSection.groups(for: .homeKit).flatMap { $0 } + [.homeAssistant]

        XCTAssertEqual(shown.count, SettingsSection.allCases.count)
        XCTAssertEqual(Set(shown), Set(SettingsSection.allCases))
    }

    /// The test bundle doesn't carry the icons, so this looks in the repo.
    func testEverySectionHasItsIcon() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("macOSBridge")
        for icon in SettingsSection.allCases.compactMap(\.phosphorIcon) {
            let file = sources.appendingPathComponent("Resources/PhosphorIcons/ph.\(icon).fill.svg")
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), icon)
        }

        // An image set whose entry names a missing file builds without it, silently
        let imageSet = sources.appendingPathComponent("Assets.xcassets/ItsytvIcon.imageset")
        let contents = try JSONSerialization.jsonObject(with: Data(contentsOf: imageSet.appendingPathComponent("Contents.json")))
        let images = try XCTUnwrap((contents as? [String: Any])?["images"] as? [[String: String]])
        for image in images {
            let name = try XCTUnwrap(image["filename"])
            XCTAssertTrue(FileManager.default.fileExists(atPath: imageSet.appendingPathComponent(name).path), name)
        }
    }
}

final class SettingsSplitViewControllerTests: XCTestCase {

    private var controller: SettingsSplitViewController!

    override func setUp() {
        super.setUp()
        controller = SettingsSplitViewController()
        _ = controller.view
    }

    override func tearDown() {
        controller = nil
        super.tearDown()
    }

    func testOpensOnGeneral() {
        XCTAssertEqual(controller.history.current, .general)
    }

    /// "Get Pro" and "Upgrade" open a section by name: they used to pass an
    /// index or a string that led to the wrong pane, or nowhere.
    func testOpensTheRequestedSection() {
        controller.open(.about)

        XCTAssertEqual(controller.history.current, .about)
        XCTAssertEqual(controller.shownSection, .about)
        XCTAssertEqual(controller.selectedSidebarSection, .about)
    }

    func testBackReturnsToThePreviousSection() {
        controller.open(.about)
        controller.goBack()

        XCTAssertEqual(controller.shownSection, .general)
        XCTAssertEqual(controller.selectedSidebarSection, .general)
        XCTAssertTrue(controller.history.canGoForward)
    }

    func testReportsEachStep() {
        var reported: [SettingsSection] = []
        controller.onNavigate = { reported.append($0.current) }

        controller.open(.menu)
        controller.goBack()
        controller.goForward()

        XCTAssertEqual(reported, [.menu, .general, .menu])
    }
}
