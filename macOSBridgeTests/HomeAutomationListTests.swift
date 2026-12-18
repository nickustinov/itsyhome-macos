//
//  HomeAutomationListTests.swift
//  macOSBridgeTests
//
//  What the automations page says about each automation, and finding one
//

import XCTest
@testable import macOSBridge

/// A small home to build automations in.
enum TestHome {

    static func characteristic(_ id: String, _ type: String, value: Double? = nil, writable: Bool = false) -> HomeAutomationData.Characteristic {
        .init(id: id, type: type, name: "Characteristic", value: value, notifies: true, isWritable: writable)
    }

    static let data = HomeAutomationData(
        devices: [
            .init(id: "door", name: "Front door", room: "Hall", type: ServiceTypes.contactSensor, characteristics: [characteristic("door.contact", CharacteristicTypes.contactSensorState, value: 0)]),
            .init(id: "motion", name: "Hall motion", room: "Hall", type: ServiceTypes.motionSensor, characteristics: [characteristic("motion.detected", CharacteristicTypes.motionDetected, value: 0)]),
            .init(id: "light", name: "Hall light", room: "Hall", type: ServiceTypes.lightbulb, characteristics: [
                characteristic("light.on", CharacteristicTypes.powerState, value: 0, writable: true),
                characteristic("light.brightness", CharacteristicTypes.brightness, value: 100, writable: true)
            ]),
            .init(id: "climate", name: "Bathroom sensor", room: "Bathroom", type: ServiceTypes.humiditySensor, characteristics: [characteristic("climate.humidity", CharacteristicTypes.currentRelativeHumidity, value: 58)]),
            .init(id: "mic", name: "Studio Microphone", room: nil, type: ServiceTypes.occupancySensor, characteristics: [characteristic("mic.use", CharacteristicTypes.occupancyDetected, value: 0)]),
            .init(id: "desk", name: "Desk", room: "Office", type: ServiceTypes.occupancySensor, characteristics: [characteristic("desk.occupied", CharacteristicTypes.occupancyDetected, value: 0)])
        ],
        scenes: [.init(id: "evening", name: "Evening")],
        canEdit: true,
        hub: .connected
    )

    static var words: HomeAutomationWords { HomeAutomationWords(data: data, macName: "Studio") }

    static func automation(
        _ name: String = "Test",
        triggers: [HomeAutomation.Trigger] = [.device(characteristic: "door.contact", .becomes(1))],
        condition: HomeAutomation.Condition? = nil,
        actions: [HomeAutomation.Action] = [.set(characteristic: "light.on", value: 1)]
    ) -> HomeAutomation {
        var automation = HomeAutomation()
        automation.id = name
        automation.name = name
        automation.triggers = triggers
        automation.condition = condition
        automation.actions = actions
        return automation
    }
}

final class HomeAutomationWordsTests: XCTestCase {

    private let words = TestHome.words

    /// Two rooms have a "Floor Lamp".
    func testASharedNameComesWithItsRoom() {
        let words = HomeAutomationWords(data: DescribeHomes.grouped)
        XCTAssertEqual(
            words.texts([.set(characteristic: "lfloor.on", value: 1), .set(characteristic: "bfloor.on", value: 1), .set(characteristic: "bfloor.bri", value: 40), .set(characteristic: "hall.on", value: 1)]),
            ["Floor Lamp (Living room) on", "Floor Lamp (Bedroom) on, 40%", "Hall light on"]
        )
        XCTAssertEqual(words.text(.device(characteristic: "bfloor.on", .becomes(0))), "Floor Lamp (Bedroom) turns off")
    }

    func testTriggers() {
        let automation = TestHome.automation(triggers: [
            .device(characteristic: "door.contact", .becomes(1)),
            .device(characteristic: "motion.detected", .becomes(1)),
            .people(.lastLeaves)
        ])
        XCTAssertEqual(words.triggers(automation), "Front door opens or Hall motion detects motion or the last person leaves")
    }

    func testAMeasurementIsNamedOnlyWhenNeeded() {
        XCTAssertEqual(words.text(.device(characteristic: "climate.humidity", .within(min: 65, max: nil))), "Bathroom sensor – humidity rises above 65%")
        XCTAssertEqual(words.text(.device(characteristic: "light.on", .becomes(0))), "Hall light turns off")
    }

    /// HomeKit knows them as occupancy, which says nothing about a microphone.
    func testThisMacsSensorsAreUsedNotOccupied() {
        XCTAssertEqual(words.text(.device(characteristic: "mic.use", .becomes(1))), "Studio Microphone starts being used")
        XCTAssertEqual(words.text(.device(characteristic: "desk.occupied", .becomes(1))), "Desk becomes occupied")
        XCTAssertEqual(words.text(.device(characteristic: "mic.use", .equal, 0)), "Studio Microphone is not in use")
    }

    func testSunAndOffsets() {
        XCTAssertEqual(words.text(.sun(.sunset, offset: 0)), "At sunset")
        XCTAssertEqual(words.text(.sun(.sunrise, offset: 0)), "At sunrise")
        XCTAssertTrue(words.text(.sun(.sunset, offset: -30)).hasSuffix("before sunset"))
        XCTAssertTrue(words.text(.sun(.sunrise, offset: 90)).hasSuffix("after sunrise"))
    }

    func testLimits() {
        var automation = TestHome.automation(condition: .all([
            .time(after: .sun(.sunset, offset: 0), before: .sun(.sunrise, offset: 0)),
            .any([.people(.nobodyHome), .device(characteristic: "light.on", .equal, 0)])
        ]))
        automation.weekdays = [2, 3, 4, 5, 6]
        XCTAssertEqual(words.limits(automation), ["Weekdays", "Only if between sunset and sunrise and (nobody is home or Hall light is off)"])
        XCTAssertEqual(words.limits(TestHome.automation()), [])
    }

    func testWeekdaysFollowTheUsersWeek() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.firstWeekday = 2
        XCTAssertEqual(HomeAutomationWords.text(weekdays: [1, 2, 4], calendar: calendar), "Mon, Wed, Sun")
        XCTAssertEqual(HomeAutomationWords.text(weekdays: [7, 1], calendar: calendar), "Weekends")
    }

    func testActionsAreGroupedByDevice() {
        var automation = TestHome.automation(actions: [
            .set(characteristic: "light.on", value: 1),
            .scene("evening"),
            .set(characteristic: "light.brightness", value: 60)
        ])
        XCTAssertEqual(words.actions(automation), "Hall light on, 60%, Evening")

        automation.actions = []
        automation.keptActionCount = 1
        XCTAssertEqual(words.actions(automation), "An action from another app")
    }

    /// "0" alone says nothing. The editor still shows it, with its name.
    func testSettingsWithoutWordsAreLeftOut() {
        var data = TestHome.data
        data.devices.append(.init(id: "ac", name: "Kitchen AC", room: "Kitchen", type: ServiceTypes.heaterCooler, characteristics: [
            TestHome.characteristic("ac.swing", CharacteristicTypes.swingMode, writable: true), TestHome.characteristic("ac.on", CharacteristicTypes.active, writable: true),
            TestHome.characteristic("ac.mode", CharacteristicTypes.targetHeaterCoolerState, writable: true)
        ]))
        let words = HomeAutomationWords(data: data, macName: "Studio")
        XCTAssertEqual(words.texts([.set(characteristic: "ac.swing", value: 0), .set(characteristic: "ac.on", value: 1), .set(characteristic: "ac.mode", value: 9)]), ["Kitchen AC on"])
        XCTAssertEqual(words.texts([.set(characteristic: "ac.swing", value: 0)]), ["Kitchen AC"])
        XCTAssertEqual(words.texts([.set(characteristic: "gone", value: 1)]), [HomeAutomationWords.missingDevice])
    }

    func testDeviceNamesKeepTheirCapitals() {
        XCTAssertEqual(HomeAutomationWords.inSentence("Opens"), "opens")
        XCTAssertEqual(HomeAutomationWords.inSentence("CO₂"), "CO₂")
        XCTAssertEqual(HomeAutomationWords.inSentence("I arrive"), "I arrive")
    }

    /// "Only if a condition from another app", "à noite" – but "I" stays.
    func testAOneLetterFirstWordIsLowercasedToo() {
        XCTAssertEqual(HomeAutomationWords.inSentence("A condition from another app"), "a condition from another app")
        XCTAssertEqual(HomeAutomationWords.inSentence("À noite"), "à noite")
        XCTAssertEqual(HomeAutomationWords.inSentence("I arrive"), "I arrive")
        XCTAssertEqual(HomeAutomationWords.inSentence("A"), "A")
        // French and Italian join a short word with an apostrophe
        XCTAssertEqual(HomeAutomationWords.inSentence("S’allume"), "s’allume")
        XCTAssertEqual(HomeAutomationWords.inSentence("L'allarme"), "l'allarme")
        XCTAssertEqual(HomeAutomationWords.inSentence("I'm home"), "I'm home")
    }

    /// German writes every noun with a capital: "Flurthermostat – Luftfeuchtigkeit"
    func testGermanNamesKeepTheirCapitals() {
        XCTAssertEqual(HomeAutomationWords.nameInSentence("Humidity", language: "en"), "humidity")
        XCTAssertEqual(HomeAutomationWords.nameInSentence("Humedad", language: "es"), "humedad")
        XCTAssertEqual(HomeAutomationWords.nameInSentence("Luftfeuchtigkeit", language: "de"), "Luftfeuchtigkeit")
        XCTAssertEqual(HomeAutomationWords.nameInSentence("CO₂", language: "en"), "CO₂")
    }
}

final class HomeAutomationListTests: XCTestCase {

    private func list(_ automations: [HomeAutomation]) -> HomeAutomationList {
        var data = TestHome.data
        data.automations = automations
        return HomeAutomationList(data: data, words: TestHome.words)
    }

    func testTheyAreSortedByName() {
        XCTAssertEqual(list([TestHome.automation("b 10"), TestHome.automation("B 2"), TestHome.automation("a")]).shown.map(\.automation.name), ["a", "B 2", "b 10"])
    }

    func testSearchLooksAtNamesDevicesAndRooms() {
        var list = list([
            TestHome.automation("Fan", triggers: [.device(characteristic: "climate.humidity", .any)]),
            TestHome.automation("Welcome")
        ])
        for (query, expected) in [("wel", ["Welcome"]), ("bathroom", ["Fan"]), ("hall", ["Fan", "Welcome"]), ("front opens", ["Welcome"]), ("garage", [])] {
            list.query = query
            XCTAssertEqual(list.shown.map(\.automation.name), expected, query)
        }
    }

    func testFilters() {
        var off = TestHome.automation("Off")
        off.isEnabled = false
        var broken = TestHome.automation("Broken")
        broken.problem = .noHomeHub
        var list = list([off, broken, TestHome.automation("On air", triggers: [.device(characteristic: "mic.use", .becomes(1))])])

        let expected: [HomeAutomationList.Filter: [String]] = [
            .all: ["Broken", "Off", "On air"], .on: ["Broken", "On air"], .off: ["Off"], .issues: ["Broken"], .thisMac: ["On air"]
        ]
        for filter in HomeAutomationList.Filter.allCases {
            list.filter = filter
            XCTAssertEqual(list.shown.map(\.automation.name), expected[filter])
        }
    }

    func testIssues() {
        func issue(_ automation: HomeAutomation) -> HomeAutomationIssue? {
            HomeAutomationIssue.issue(of: automation, words: TestHome.words)
        }
        XCTAssertNil(issue(TestHome.automation()))
        XCTAssertEqual(issue(TestHome.automation(triggers: [.device(characteristic: "gone", .any)])), .missingDevice)
        XCTAssertEqual(issue(TestHome.automation(condition: .any([.device(characteristic: "gone", .equal, 1)]))), .missingDevice)
        XCTAssertEqual(issue(TestHome.automation(actions: [])), .noActions)
        XCTAssertEqual(issue(TestHome.automation(triggers: [])), .noTriggers)

        // Shortcuts made in the Home app can't be read, but they're there
        var shortcut = TestHome.automation(actions: [])
        shortcut.keptActionCount = 1
        XCTAssertNil(issue(shortcut))
    }
}
