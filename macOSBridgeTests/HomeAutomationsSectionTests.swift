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

    private func makeSection(groups: @escaping (MenuData) -> [DeviceGroup] = { _ in [] }) -> HomeAutomationsSection {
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
        ), groups: groups)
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

    /// Without the card above it, it would only repeat the page's title.
    func testTheListHasAHeadingBelowTheDescription() {
        func headers(_ availability: DescribeIt.Availability) -> Int {
            let client = HomeAutomationClient(load: { self.data }, save: { _, _ in }, delete: { _, _ in }, run: { _, _ in })
            let section = HomeAutomationsSection(client: client, availability: availability, groups: { _ in [] })
            return section.stackView.arrangedSubviews.filter { $0 is SettingsSectionHeader }.count
        }
        XCTAssertEqual(headers(.turnedOff), 1)
        XCTAssertEqual(headers(.unsupported), 0)
    }

    /// The examples slide open while the field is typed in, so they aren't always in the way.
    func testTheExamplesShowWhileTheFieldIsTypedIn() throws {
        struct UnusedModel: DescriberModel {
            func cut(_ sentence: String) async throws -> SentenceCut { throw DescriberRefusal() }
            func choose(_ words: String, from options: [String], isAction: Bool) async throws -> String { throw DescriberRefusal() }
        }
        let client = HomeAutomationClient(load: { self.data }, save: { _, _ in }, delete: { _, _ in }, run: { _, _ in })
        let section = HomeAutomationsSection(client: client, availability: .ready(UnusedModel()), groups: { _ in [] })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = section
        window.layoutIfNeeded()
        let field = try XCTUnwrap(section.describeField)
        let drawer = section.examplesDrawer
        XCTAssertFalse(section.examplesStack.arrangedSubviews.isEmpty)
        XCTAssertFalse(drawer.isOpen)
        XCTAssertEqual(drawer.frame.height, 0)

        // Only the examples move: the field stays where it is while they slide
        func fieldTop() -> CGFloat {
            window.layoutIfNeeded()
            return field.convert(field.bounds, to: nil).maxY
        }
        let top = fieldTop()
        window.makeFirstResponder(field.field)
        XCTAssertTrue(drawer.isOpen)
        var heights: [CGFloat] = []
        for _ in 0..<6 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            XCTAssertEqual(fieldTop(), top, accuracy: 0.5)
            heights.append(drawer.frame.height)
        }
        XCTAssertGreaterThan(heights.last ?? 0, 20)

        window.makeFirstResponder(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        XCTAssertFalse(drawer.isOpen)
        XCTAssertEqual(fieldTop(), top, accuracy: 0.5)
        XCTAssertEqual(drawer.frame.height, 0, accuracy: 0.5)
    }

    /// They are kept on the Mac, and HomeKit's data comes without them.
    func testGroupsAreAdded() {
        let room = UUID()
        let menuData = MenuData(homes: [], rooms: [RoomData(uniqueIdentifier: room, name: "Office")], accessories: [], scenes: [], selectedHomeId: nil)
        let section = makeSection { _ in
            [DeviceGroup(name: "Floor lamps", deviceIds: ["light"], roomId: room.uuidString), DeviceGroup(name: "Everywhere", deviceIds: ["desk"])]
        }
        XCTAssertEqual(section.data?.groups, [])
        section.configure(with: menuData)
        XCTAssertEqual(section.data?.groups, [
            .init(name: "Floor lamps", room: "Office", devices: ["light"]), .init(name: "Everywhere", room: nil, devices: ["desk"])
        ])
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
        home.scenes += [
            .init(id: "unlocked", name: "Home unlocked", actions: [.set(characteristic: "light.on", value: 1), .set(characteristic: "lock.target", value: 0)]),
            .init(id: "locked", name: "Home locked", actions: [.set(characteristic: "lock.target", value: 1)])
        ]
        let words = HomeAutomationWords(data: home)
        XCTAssertTrue(words.isSensitive(.scene("unlocked")))
        XCTAssertFalse(words.isSensitive(.scene("locked")))
        XCTAssertTrue(words.isSensitive(.set(characteristic: "lock.target", value: 0)))
        XCTAssertFalse(words.isSensitive(.set(characteristic: "lock.target", value: 1)))
        XCTAssertTrue(words.isSensitive(.set(characteristic: "alarm.target", value: 3)))
        XCTAssertFalse(words.isSensitive(.set(characteristic: "alarm.target", value: 1)))
        XCTAssertFalse(words.isSensitive(.set(characteristic: "light.on", value: 0)))
    }
}
