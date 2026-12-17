//
//  HomeAutomationsSectionTests.swift
//  macOSBridgeTests
//
//  Settings → Automations
//

import XCTest
@testable import macOSBridge

final class HomeAutomationsSectionTests: XCTestCase {

    private var data = TestHome.data
    private var saved: [HomeAutomationChange] = []
    private var ran: [[HomeAutomation.Action]] = []
    private var saveError: String?
    private var wasPro = false

    override func setUp() {
        super.setUp()
        wasPro = ProStatusCache.shared.isPro
        ProStatusCache.shared.isPro = true
        data.automations = [TestHome.automation("Welcome"), TestHome.automation("Fan", triggers: [.device(characteristic: "climate.humidity", .within(min: 65, max: nil))])]
    }

    override func tearDown() {
        ProStatusCache.shared.isPro = wasPro
        super.tearDown()
    }

    private func makeSection() -> HomeAutomationsSection {
        HomeAutomationsSection(client: HomeAutomationClient(
            load: { self.data },
            save: { change, completion in
                self.saved.append(change)
                if self.saveError == nil, let index = self.data.automations.firstIndex(where: { $0.id == change.edited.id }) {
                    self.data.automations[index] = change.edited
                }
                completion(self.saveError)
            },
            delete: { _, completion in completion(nil) },
            run: { actions, completion in
                self.ran.append(actions)
                completion(nil)
            }
        ))
    }

    private func rows(_ section: HomeAutomationsSection) -> [SettingsRow] {
        section.listCard.rows.compactMap { $0 as? SettingsRow }
    }

    private func toggle(_ row: SettingsRow) throws -> NSSwitch {
        try XCTUnwrap(controls(in: row).compactMap { $0 as? NSSwitch }.first)
    }

    private func controls(in view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + controls(in: $0) }
    }

    func testEachSaysWhatItDoes() {
        let section = makeSection()
        XCTAssertEqual(rows(section).map(\.titleLabel.stringValue), ["Fan", "Welcome"])
        XCTAssertEqual(rows(section)[1].subtitleLabel?.stringValue, "Front door opens\n→ Hall light on")
        XCTAssertTrue(section.hubCard.isHidden)
    }

    func testSwitchingOneOffSavesOnlyThat() throws {
        let section = makeSection()
        try toggle(rows(section)[1]).performClick(nil)

        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved[0].original?.isEnabled, true)
        XCTAssertEqual(HomeAutomationSaver.steps(from: try XCTUnwrap(saved[0].original), to: saved[0].edited), [.setEnabled(false)])
    }

    /// The switch goes back when HomeKit refuses.
    func testAFailedChangeShowsWhatHomeKitHas() throws {
        saveError = "No"
        let section = makeSection()
        try toggle(rows(section)[1]).performClick(nil)

        XCTAssertEqual(try toggle(rows(section)[1]).state, .on)
    }

    func testSearching() {
        let section = makeSection()
        section.searchField.stringValue = "bathroom"
        section.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        XCTAssertEqual(rows(section).map(\.titleLabel.stringValue), ["Fan"])
    }

    func testAMissingHubIsSaidOnce() {
        data.hub = .missing
        data.automations = data.automations.map { automation in
            var automation = automation
            automation.problem = .noHomeHub
            return automation
        }
        let section = makeSection()
        XCTAssertFalse(section.hubCard.isHidden)
        XCTAssertFalse(rows(section).contains { $0.subviews.contains { $0 is WarningLabel } })
    }

    func testOthersOnlyLook() throws {
        data.canEdit = false
        let section = makeSection()
        XCTAssertFalse(try toggle(rows(section)[0]).isEnabled)
        XCTAssertNil(rows(section)[0].menu)
        XCTAssertNil(rows(section)[0].onClick)
        XCTAssertFalse(section.hubCard.isHidden)
    }

    func testARowCanBeClicked() {
        XCTAssertTrue(rows(makeSection()).allSatisfy { $0.onClick != nil })
    }

    func testWithoutProEverythingShowsAndNothingCanBeUsed() throws {
        ProStatusCache.shared.isPro = false
        let section = makeSection()
        XCTAssertEqual(rows(section).count, 2)
        XCTAssertTrue(rows(section).allSatisfy(\.isDimmed))
        XCTAssertFalse(try toggle(rows(section)[0]).isEnabled)
    }

    // MARK: - Testing the actions

    func testSensitiveActions() {
        var home = TestHome.data
        home.devices.append(.init(id: "lock", name: "Front lock", room: "Hall", type: ServiceTypes.lock, characteristics: [
            TestHome.characteristic("lock.target", CharacteristicTypes.lockTargetState, writable: true)
        ]))
        home.devices.append(.init(id: "alarm", name: "Alarm", room: nil, type: ServiceTypes.securitySystem, characteristics: [
            TestHome.characteristic("alarm.target", CharacteristicTypes.securitySystemTargetState, writable: true)
        ]))
        let words = HomeAutomationWords(data: home)
        XCTAssertTrue(words.isSensitive(.set(characteristic: "lock.target", value: 0)))
        XCTAssertFalse(words.isSensitive(.set(characteristic: "lock.target", value: 1)))
        XCTAssertTrue(words.isSensitive(.set(characteristic: "alarm.target", value: 3)))
        XCTAssertFalse(words.isSensitive(.set(characteristic: "alarm.target", value: 1)))
        XCTAssertFalse(words.isSensitive(.set(characteristic: "light.on", value: 0)))
    }
}
