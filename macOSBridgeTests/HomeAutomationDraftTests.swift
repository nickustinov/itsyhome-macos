//
//  HomeAutomationDraftTests.swift
//  macOSBridgeTests
//
//  Editing an automation, and what is true right now
//

import CoreLocation
import XCTest
@testable import macOSBridge

final class HomeAutomationDraftTests: XCTestCase {

    private let data = TestHome.data
    private let words = TestHome.words

    private func draft(_ automation: HomeAutomation? = nil, isCopy: Bool = false) -> HomeAutomationDraft {
        HomeAutomationDraft(automation, isCopy: isCopy, data: data, words: words)
    }

    private func device(_ id: String) -> HomeAutomationData.Device {
        data.devices.first { $0.id == id }!
    }

    private let lightOff = HomeAutomation.Condition.device(characteristic: "light.on", .equal, 0)
    private let dark = HomeAutomation.Condition.time(after: .sun(.sunset, offset: 0), before: .sun(.sunrise, offset: 0))

    // MARK: - Opening

    /// Otherwise saving would rewrite what nobody touched.
    func testOpeningChangesNothing() {
        for condition in [nil, lightOff, .all([lightOff, dark]), .any([lightOff, .all([dark, .people(.iAmHome)])]), .all([.kept([0]), .any([dark, .kept([1, 1])])])] {
            let automation = TestHome.automation(condition: condition)
            XCTAssertFalse(draft(automation).hasChanges)
        }
    }

    func testACopyIsNew() {
        let copy = draft(TestHome.automation("Welcome"), isCopy: true)
        XCTAssertNil(copy.change.original)
        XCTAssertEqual(copy.change.source, "Welcome")
        XCTAssertEqual(copy.edited.triggers, TestHome.automation().triggers)
        XCTAssertEqual(copy.edited.id, "")
    }

    // MARK: - What's missing

    func testItNeedsATriggerAndAnAction() {
        var new = draft()
        XCTAssertEqual(new.missing, .trigger)
        new.addTrigger(words.firstTrigger(device("door"))!)
        XCTAssertEqual(new.missing, .action)
        new.addDevice(device("light"))
        XCTAssertNil(new.missing)

        new.addCondition(.device(characteristic: "gone", .equal, 1))
        XCTAssertEqual(new.missing, .device)
    }

    func testWithoutANameItGetsOneHomeKitAccepts() {
        var new = draft()
        new.addTrigger(.device(characteristic: "climate.humidity", .within(min: 65, max: nil)))
        XCTAssertEqual(new.edited.name, "Bathroom sensor humidity rises above 65")
        new.setName("  Fan ")
        XCTAssertEqual(new.edited.name, "Fan")
        XCTAssertEqual("“On air” – it's 5%".homeKitName, "On air it's 5")
    }

    // MARK: - Conditions

    func testConditionsBecomeAGroupOnlyWhenThereAreSeveral() {
        var draft = draft()
        draft.addCondition(dark)
        XCTAssertEqual(draft.condition, dark)
        draft.addCondition(lightOff)
        XCTAssertEqual(draft.condition, .all([dark, lightOff]))
        draft.setMatch(.any)
        XCTAssertEqual(draft.condition, .any([dark, lightOff]))
    }

    func testAlternatives() {
        var draft = draft()
        draft.addCondition(dark)
        draft.addCondition(lightOff)
        draft.addAlternative(.people(.nobodyHome), to: 1)
        XCTAssertEqual(draft.condition, .all([dark, .any([lightOff, .people(.nobodyHome)])]))

        draft.setCondition(.people(.iAmAway), at: .init(row: 1, part: 1))
        XCTAssertEqual(draft.condition(at: .init(row: 1, part: 1)), .people(.iAmAway))

        draft.removeCondition(at: .init(row: 1, part: 0))
        XCTAssertEqual(draft.condition, .all([dark, .people(.iAmAway)]))
    }

    /// "a or (b or c)" is just "a or b or c".
    func testChangingTheMatchOpensGroups() {
        var draft = draft(TestHome.automation(condition: .all([dark, .any([lightOff, .people(.iAmHome)])])))
        draft.setMatch(.any)
        XCTAssertEqual(draft.condition, .any([dark, lightOff, .people(.iAmHome)]))
    }

    // MARK: - Actions

    func testADevicesSettingsShareARow() {
        var draft = draft()
        draft.addDevice(device("light"))
        draft.addScene("evening")
        draft.set("light.brightness", to: 60)
        XCTAssertEqual(draft.actionRows, [
            .device(id: "light", settings: [.init(characteristic: "light.on", value: 1), .init(characteristic: "light.brightness", value: 60)]),
            .scene(id: "evening")
        ])

        draft.remove(draft.actionRows[0])
        XCTAssertEqual(draft.automation.actions, [.scene("evening")])
    }

    func testSwitchingOffDropsTheBrightness() {
        var draft = draft()
        draft.addDevice(device("light"))
        draft.set("light.brightness", to: 60)
        draft.set("light.on", to: 0)
        XCTAssertEqual(draft.automation.actions, [.set(characteristic: "light.on", value: 0)])

        // Asking for a brightness means asking for light
        draft.set("light.brightness", to: 30)
        XCTAssertEqual(draft.automation.actions, [.set(characteristic: "light.on", value: 1), .set(characteristic: "light.brightness", value: 30)])
    }

    func testEveryDayIsNoDaysAtAll() {
        var draft = draft()
        draft.setRepeat(weekdays: [7, 6, 5, 4, 3, 2, 1], once: false)
        XCTAssertEqual(draft.automation.weekdays, [])
        draft.setRepeat(weekdays: [6, 2], once: true)
        XCTAssertEqual(draft.automation.weekdays, [2, 6])
        XCTAssertTrue(draft.automation.runsOnce)
    }

    // MARK: - What devices offer

    func testASensorStartsFromItsReading() {
        XCTAssertEqual(words.firstTrigger(device("climate")), .device(characteristic: "climate.humidity", .within(min: 58, max: nil)))
        XCTAssertEqual(words.firstCondition(device("climate")), .device(characteristic: "climate.humidity", .above, 58))
        XCTAssertEqual(words.firstTrigger(device("door")), .device(characteristic: "door.contact", .becomes(1)))
    }

    func testOptionsAreNamedWhenADeviceHasSeveral() {
        XCTAssertEqual(words.triggerOptions(device("light")).map(\.name), [nil, "Brightness"])
        XCTAssertEqual(words.triggerOptions(device("door")).map { $0.options.map(\.title) }, [["Opens", "Closes", "Changes"]])
        XCTAssertEqual(words.conditionOptions(device("door")).map { $0.options.map(\.title) }, [["Is open", "Is closed"]])
    }

    /// Changing "rises above" to "drops below" keeps the number.
    func testChangingTheOptionKeepsTheNumber() throws {
        let options = try XCTUnwrap(words.triggerOptions(device("climate")).first?.options)
        XCTAssertEqual(words.trigger(options[1], numbers: [65]), .device(characteristic: "climate.humidity", .within(min: nil, max: 65)))
        XCTAssertEqual(words.trigger(options[2], numbers: [65]), .device(characteristic: "climate.humidity", .within(min: 65, max: 70)))
        XCTAssertEqual(words.trigger(options[2], numbers: [40, 60]), .device(characteristic: "climate.humidity", .within(min: 40, max: 60)))
    }
}

final class HomeAutomationNowTests: XCTestCase {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private let greenwich = CLLocationCoordinate2D(latitude: 51.48, longitude: 0)

    private func date(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: hour, minute: minute))!
    }

    private func now(_ hour: Int, values: [String: Double] = [:], knowsSun: Bool = true) -> HomeAutomationNow {
        let sun = knowsSun ? SunTimes(on: date(hour), at: greenwich, calendar: calendar) : nil
        return HomeAutomationNow(values: values, date: date(hour), sun: sun, calendar: calendar)
    }

    private func clock(_ hour: Int) -> HomeAutomation.Moment { .clock(.init(hour: hour, minute: 0)) }

    /// Greenwich in mid-December, to a couple of minutes.
    func testSunTimes() throws {
        let sun = try XCTUnwrap(SunTimes(on: date(10), at: greenwich, calendar: calendar))
        XCTAssertEqual(sun.sunrise.timeIntervalSince(date(7, 59)), 0, accuracy: 150)
        XCTAssertEqual(sun.sunset.timeIntervalSince(date(15, 51)), 0, accuracy: 150)
        XCTAssertNil(SunTimes(on: date(10), at: .init(latitude: 78, longitude: 15), calendar: calendar))
    }

    func testTimeWindowsCanGoPastMidnight() {
        let night = HomeAutomation.Condition.time(after: clock(22), before: clock(6))
        XCTAssertEqual(now(23).isTrue(night), true)
        XCTAssertEqual(now(3).isTrue(night), true)
        XCTAssertEqual(now(12).isTrue(night), false)
        XCTAssertEqual(now(12).isTrue(.time(after: clock(9), before: nil)), true)
        XCTAssertEqual(now(12).isTrue(.time(after: nil, before: clock(9))), false)
    }

    func testTheSunIsUnknownWithoutALocation() {
        let dark = HomeAutomation.Condition.time(after: .sun(.sunset, offset: 0), before: .sun(.sunrise, offset: 0))
        XCTAssertEqual(now(20).isTrue(dark), true)
        XCTAssertEqual(now(12).isTrue(dark), false)
        XCTAssertNil(now(20, knowsSun: false).isTrue(dark))
    }

    func testDevices() {
        let now = now(12, values: ["a": 1, "t": 19.5])
        XCTAssertEqual(now.isTrue(.device(characteristic: "a", .equal, 1)), true)
        XCTAssertEqual(now.isTrue(.device(characteristic: "t", .above, 21)), false)
        XCTAssertNil(now.isTrue(.device(characteristic: "gone", .equal, 1)))
    }

    /// One false is enough for "all", whatever else isn't known.
    func testUnknownsCountOnlyWhenTheyMatter() {
        let now = now(12, values: ["a": 1])
        let yes = HomeAutomation.Condition.device(characteristic: "a", .equal, 1)
        let no = HomeAutomation.Condition.device(characteristic: "a", .equal, 0)
        let unknown = HomeAutomation.Condition.people(.iAmHome)
        XCTAssertEqual(now.isTrue(.all([unknown, no])), false)
        XCTAssertNil(now.isTrue(.all([unknown, yes])))
        XCTAssertEqual(now.isTrue(.any([unknown, yes])), true)
        XCTAssertNil(now.isTrue(.any([unknown, no])))
    }

    /// 16 December 2026 is a Wednesday.
    func testWeekdaysCountToo() {
        var automation = TestHome.automation()
        XCTAssertEqual(now(12).isTrue(automation), true)
        automation.weekdays = [1, 7]
        XCTAssertEqual(now(12).isTrue(automation), false)
        automation.weekdays = [4]
        XCTAssertEqual(now(12).isTrue(automation), true)
    }
}
