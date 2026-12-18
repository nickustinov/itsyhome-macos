//
//  HomeAutomationEditorTests.swift
//  macOSBridgeTests
//
//  The sheet for creating and editing an automation
//

import XCTest
@testable import macOSBridge

final class HomeAutomationEditorTests: XCTestCase {

    private var saved: [HomeAutomationChange] = []
    private var ran: [[HomeAutomation.Action]] = []
    private var saveError: String?

    private func editor(_ automation: HomeAutomation? = nil, data: HomeAutomationData = TestHome.data) -> HomeAutomationEditorPanel {
        HomeAutomationEditorPanel(
            draft: HomeAutomationDraft(automation, data: data, words: HomeAutomationWords(data: data, macName: "Studio")),
            client: HomeAutomationClient(
                load: { data },
                save: { change, completion in
                    self.saved.append(change)
                    completion(self.saveError)
                },
                delete: { _, completion in completion(nil) },
                run: { actions, completion in
                    self.ran.append(actions)
                    completion(nil)
                }
            )
        )
    }

    private func all<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        view.subviews.flatMap { (($0 as? T).map { [$0] } ?? []) + all(type, in: $0) }
    }

    private func texts(_ card: SettingsCardView) -> [String] {
        all(NSTextField.self, in: card).map(\.stringValue).filter { !$0.isEmpty }
    }

    /// What the pop-ups of a card show.
    private func words(_ card: SettingsCardView) -> [String?] {
        all(WordPopUpButton.self, in: card).map(\.titleOfSelectedItem)
    }

    private func choose(_ title: String, in popUp: WordPopUpButton) throws {
        let index = popUp.indexOfItem(withTitle: title)
        XCTAssertGreaterThanOrEqual(index, 0, title)
        let item = try XCTUnwrap(popUp.item(at: index))
        _ = item.target?.perform(item.action, with: item)
    }

    // MARK: - Creating

    func testANewOneCanBeSavedOnceItHasATriggerAndAnAction() {
        let editor = editor()
        XCTAssertFalse(editor.saveButton.isEnabled)
        editor.add(.device(id: "door"), as: .trigger)
        XCTAssertFalse(editor.saveButton.isEnabled)
        editor.add(.device(id: "light"), as: .action)
        XCTAssertTrue(editor.saveButton.isEnabled)
        XCTAssertEqual(editor.summaryLabel.stringValue, "Front door opens\n→ Hall light on")
        XCTAssertEqual(editor.nameField.placeholderString, "Front door opens")

        editor.saveTapped()
        XCTAssertEqual(saved.count, 1)
        XCTAssertNil(saved[0].original)
        XCTAssertEqual(saved[0].edited.name, "Front door opens")
        XCTAssertEqual(saved[0].actionsName, "Front door opens actions")
    }

    func testEachChoiceMakesARow() {
        let editor = editor()
        for choice in [HomeAutomationChoices.Choice.time, .sun, .people, .device(id: "climate")] {
            editor.add(choice, as: .trigger)
        }
        XCTAssertEqual(editor.draft.automation.triggers.count, 4)
        XCTAssertEqual(editor.triggersCard.rows.count, 5) // and "Add trigger"
        XCTAssertEqual(words(editor.triggersCard), ["sunset", "The first person arrives", "Rises above"])

        for choice in [HomeAutomationChoices.Choice.time, .people, .device(id: "motion")] {
            editor.add(choice, as: .condition)
        }
        XCTAssertEqual(editor.conditionsCard.rows.count, 4)
        XCTAssertEqual(Array(words(editor.conditionsCard).prefix(3)), ["At night", "Someone is home", "Motion detected"])
    }

    // MARK: - Editing

    func testChangingAWord() throws {
        let editor = editor(TestHome.automation())
        try choose("Closes", in: all(WordPopUpButton.self, in: editor.triggersCard)[0])
        XCTAssertEqual(editor.draft.automation.triggers, [.device(characteristic: "door.contact", .becomes(0))])
        XCTAssertEqual(words(editor.triggersCard), ["Closes"])
    }

    /// Typing keeps the row, so the other edge and the menu must not use what
    /// was there when the row was made.
    func testNumbersTypedOneAfterTheOther() throws {
        let editor = editor(TestHome.automation(triggers: [.device(characteristic: "climate.humidity", .within(min: 40, max: 60))]))
        let fields = all(NumberWord.self, in: editor.triggersCard)
        XCTAssertEqual(fields.map(\.field.stringValue), ["40", "60"])
        fields[0].field.stringValue = "45"
        fields[0].commit()
        fields[1].field.stringValue = "70"
        fields[1].commit()
        XCTAssertEqual(editor.draft.automation.triggers, [.device(characteristic: "climate.humidity", .within(min: 45, max: 70))])

        try choose("Rises above", in: all(WordPopUpButton.self, in: editor.triggersCard)[0])
        XCTAssertEqual(editor.draft.automation.triggers, [.device(characteristic: "climate.humidity", .within(min: 45, max: nil))])
    }

    func testNonsenseIsPutBack() {
        let editor = editor(TestHome.automation(triggers: [.device(characteristic: "climate.humidity", .within(min: 40, max: nil))]))
        let field = all(NumberWord.self, in: editor.triggersCard)[0]
        field.field.stringValue = "lots"
        field.commit()
        XCTAssertEqual(field.field.stringValue, "40")
        XCTAssertFalse(editor.draft.hasChanges)
    }

    func testTimesOfAWindowAreKeptApart() throws {
        let editor = editor(TestHome.automation(condition: .time(after: .clock(.init(hour: 22, minute: 0)), before: .clock(.init(hour: 6, minute: 0)))))
        let times = all(TimeWord.self, in: editor.conditionsCard)
        for (word, hour) in zip(times, [23, 7]) {
            word.dateValue = try XCTUnwrap(Calendar.current.date(from: DateComponents(hour: hour, minute: 30)))
            word.sendAction(word.action, to: word.target)
        }
        XCTAssertEqual(editor.draft.condition, .time(after: .clock(.init(hour: 23, minute: 30)), before: .clock(.init(hour: 7, minute: 30))))
    }

    // MARK: - Lengths

    private func turnOffWord(_ editor: HomeAutomationEditorPanel) throws -> WordPopUpButton {
        try XCTUnwrap(all(WordPopUpButton.self, in: editor.actionsCard).last)
    }

    /// Apple's Home app stops at 4 hours.
    func testTurningOffAgainAfterUpToADay() throws {
        let editor = editor(TestHome.automation())
        for length in [12 * 3600, 24 * 3600] {
            try choose("After \(HomeAutomationWords.duration(length))", in: turnOffWord(editor))
            XCTAssertEqual(editor.draft.automation.turnOffAfter, length)
        }
        XCTAssertEqual(try turnOffWord(editor).lastItem?.title, "Other…")
    }

    func testALengthThatIsNotInTheMenuIsShown() throws {
        var automation = TestHome.automation()
        automation.turnOffAfter = 36 * 3600
        XCTAssertEqual(try turnOffWord(editor(automation)).titleOfSelectedItem, "After \(HomeAutomationWords.duration(36 * 3600))")
    }

    func testHoursBeforeAndAfterTheSun() throws {
        let editor = editor(TestHome.automation(triggers: [.sun(.sunset, offset: 0)]))
        for offset in [-360, 240] {
            try choose(HomeAutomationWords.text(.sunrise, offset: offset), in: all(WordPopUpButton.self, in: editor.triggersCard)[0])
            XCTAssertEqual(editor.draft.automation.triggers, [.sun(.sunrise, offset: offset)])
        }
    }

    /// "Other…" asks for something; it's not a choice itself.
    func testOtherLeavesTheWord() throws {
        let item = NSMenuItem(title: "After 1 hour", action: nil, keyEquivalent: "")
        let word = WordPopUpButton([item], selected: item, label: "")
        var asked: NSView?
        word.addOther { asked = $0 }
        word.select(word.lastItem)
        try choose("Other…", in: word)
        XCTAssertEqual(word.titleOfSelectedItem, "After 1 hour")
        XCTAssertIdentical(asked, word)
    }

    func testAGroupReadsAsOr() {
        let editor = editor(TestHome.automation(condition: .all([
            .people(.nobodyHome),
            .any([.device(characteristic: "light.on", .equal, 0), .device(characteristic: "motion.detected", .equal, 0)])
        ])))
        XCTAssertEqual(editor.conditionsCard.rows.count, 4)
        XCTAssertTrue(texts(editor.conditionsCard).contains("or"))
    }

    /// An automation can't hold a group, so each of its devices gets a row.
    func testAddingAGroup() {
        let editor = editor(data: DescribeHomes.grouped)
        editor.add(.devices(ids: ["s1", "s2", "s3"]), as: .action)
        XCTAssertEqual(editor.draft.automation.actions, ["s1", "s2", "s3"].map { .set(characteristic: "\($0).on", value: 1) })
        XCTAssertEqual(editor.actionsCard.rows.count, 4) // and "Add action"
    }

    /// Apple Home lists the scene that holds its actions. Said once there is
    /// something to save, and only if saving makes one.
    func testTheSceneItMakesIsMentioned() {
        let editor = editor()
        XCTAssertTrue(editor.sceneLabel.isHidden)
        editor.add(.sun, as: .trigger)
        editor.add(.scene(id: "evening"), as: .action)
        XCTAssertTrue(editor.sceneLabel.isHidden)
        editor.add(.device(id: "light"), as: .action)
        XCTAssertFalse(editor.sceneLabel.isHidden)
        XCTAssertTrue(editor.sceneLabel.stringValue.contains("“At sunset actions”"), editor.sceneLabel.stringValue)

        // It has one already
        XCTAssertTrue(self.editor(TestHome.automation()).sceneLabel.isHidden)
        XCTAssertFalse(self.editor(TestHome.automation(actions: [.scene("evening")])).draft.makesScene)
    }

    func testRemovingARow() throws {
        let editor = editor(TestHome.automation())
        let row = try XCTUnwrap(editor.actionsCard.rows.first as? EditorRow)
        row.removeButton?.performClick(nil)
        XCTAssertEqual(editor.draft.automation.actions, [])
        XCTAssertFalse(editor.saveButton.isEnabled)
    }

    // MARK: - Live states

    func testTheStatesFollowTheHome() {
        let editor = editor(TestHome.automation(condition: .device(characteristic: "light.on", .equal, 1)))
        XCTAssertTrue(texts(editor.triggersCard).contains("Now closed"))
        XCTAssertTrue(texts(editor.conditionsCard).contains("Now off"))
        XCTAssertEqual(editor.nowLabel.stringValue, "Right now it wouldn't run.")

        NotificationCenter.default.post(name: .homeCharacteristicDidChange, object: nil, userInfo: ["id": "light.on", "value": 1.0])
        let updated = expectation(description: "updated")
        DispatchQueue.main.async { updated.fulfill() }
        wait(for: [updated], timeout: 1)
        XCTAssertTrue(texts(editor.conditionsCard).contains("✓ Now on"))
        XCTAssertEqual(editor.nowLabel.stringValue, "Right now it would run.")
    }

    // MARK: - Saving

    func testSavingWithoutAChangeWritesNothing() {
        editor(TestHome.automation()).saveTapped()
        XCTAssertEqual(saved.count, 0)
    }

    func testAFailedSaveKeepsTheSheet() {
        saveError = "No"
        let editor = editor(TestHome.automation())
        var closed = false
        editor.onSave = { closed = true }
        editor.add(.sun, as: .trigger)
        editor.saveTapped()
        XCTAssertFalse(closed)
        XCTAssertTrue(editor.saveButton.isEnabled)
    }

    // MARK: - Layout

    /// All rows show without scrolling, also the ones added later – as far as
    /// the screen allows (CI's is short).
    func testTheSheetMakesRoomForItsRows() throws {
        let editor = editor(TestHome.automation())
        let sheet = editor.makeSheet()
        let scroll = try XCTUnwrap(all(NSScrollView.self, in: editor).first)
        for choice in [HomeAutomationChoices.Choice.sun, .people, .time] {
            editor.add(choice, as: .trigger)
        }
        sheet.layoutIfNeeded()
        let rows = try XCTUnwrap(scroll.documentView).frame.height, content = try XCTUnwrap(sheet.contentView).frame.height
        let fits = scroll.frame.height >= rows - 1, atScreenLimit = content >= HomeAutomationEditorPanel.tallestContent(of: sheet) - 1
        XCTAssertTrue(fits || atScreenLimit, "rows \(rows), shown \(scroll.frame.height), sheet \(content)")
    }

    /// Dragged larger, only the list of rows gets the space, and it stays that
    /// large when a row goes.
    func testALargerSheetKeepsItsSize() throws {
        let editor = editor(TestHome.automation(triggers: [.sun(.sunset, offset: 0), .people(.firstArrives)]))
        let sheet = editor.makeSheet()
        sheet.layoutIfNeeded()
        let name = editor.nameField.superview!.frame.height
        sheet.setContentSize(NSSize(width: 620, height: sheet.contentView!.frame.height + 60))
        sheet.layoutIfNeeded()
        XCTAssertEqual(editor.nameField.superview!.frame.height, name)

        let height = sheet.frame.height
        try XCTUnwrap(editor.triggersCard.rows.first as? EditorRow).removeButton?.performClick(nil)
        sheet.layoutIfNeeded()
        XCTAssertEqual(sheet.frame.height, height)
        XCTAssertEqual(editor.nameField.superview!.frame.height, name)
    }

    /// Long names wrap inside the sheet instead of widening it.
    func testLongNamesWrap() throws {
        var data = TestHome.data
        data.devices[0] = .init(id: "door", name: "The door between the kitchen and the conservatory at the back of the house", room: "Hall", type: ServiceTypes.contactSensor, characteristics: data.devices[0].characteristics)
        let editor = editor(TestHome.automation(), data: data)
        let sheet = editor.makeSheet()
        sheet.layoutIfNeeded()
        XCTAssertEqual(sheet.contentView?.frame.width, 620)
        let row = try XCTUnwrap(editor.triggersCard.rows.first)
        XCTAssertGreaterThan(row.frame.height, 50)
        for view in all(WordPopUpButton.self, in: row) + all(WordButton.self, in: row) as [NSView] {
            XCTAssertLessThanOrEqual(view.convert(view.bounds, to: row).maxX, row.bounds.maxX)
        }
    }
}

final class LengthPickerTests: XCTestCase {

    private var picked: [(minutes: Int, ending: Int)] = []

    private func picker(_ minutes: Int, units: [LengthPickerController.Unit] = [.minutes, .hours, .days], limit: Int = 7 * 1440, endings: [String] = [], ending: Int = 0) -> LengthPickerController {
        let picker = LengthPickerController(minutes: minutes, units: units, limit: limit, endings: endings, ending: ending) { self.picked.append(($0, $1)) }
        picker.loadViewIfNeeded()
        return picker
    }

    private func type(_ text: String, in picker: LengthPickerController) {
        picker.field.stringValue = text
        picker.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    }

    func testItStartsWithTheLongestUnitThatFits() {
        for (minutes, number, unit) in [(45, "45", 0), (90, "90", 0), (720, "12", 1), (2880, "2", 2)] {
            let picker = picker(minutes)
            XCTAssertEqual(picker.field.stringValue, number)
            XCTAssertEqual(picker.unitPopUp.indexOfSelectedItem, unit)
        }
    }

    func testPicking() {
        let picker = picker(60)
        type("16", in: picker)
        picker.setButton.performClick(nil)
        XCTAssertEqual(picked.map(\.minutes), [16 * 60])

        type(1.5.formatted(), in: picker)
        picker.setButton.performClick(nil)
        XCTAssertEqual(picked.last?.minutes, 90)
    }

    func testOnlyLengthsThatWorkCanBeSet() {
        let picker = picker(60)
        for text in ["", "lots", "0", "-3", "169"] {
            type(text, in: picker)
            XCTAssertFalse(picker.setButton.isEnabled, text)
        }
        type("168", in: picker)
        XCTAssertTrue(picker.setButton.isEnabled)

        // A longer unit can take it over the limit
        picker.unitPopUp.selectItem(at: 2)
        picker.unitPopUp.sendAction(picker.unitPopUp.action, to: picker.unitPopUp.target)
        XCTAssertFalse(picker.setButton.isEnabled)
    }

    func testEndings() {
        let picker = picker(150, units: [.minutes, .hours], limit: 720, endings: ["before sunset", "after sunset"], ending: 1)
        XCTAssertEqual(picker.endingPopUp.titleOfSelectedItem, "after sunset")
        picker.endingPopUp.selectItem(at: 0)
        picker.setButton.performClick(nil)
        XCTAssertEqual(picked.map(\.minutes), [150])
        XCTAssertEqual(picked.map(\.ending), [0])
    }
}

final class HomeAutomationChoicesTests: XCTestCase {

    private func choices(_ use: DeviceFeature.Uses) -> HomeAutomationChoices {
        HomeAutomationChoices(use, data: TestHome.data, words: TestHome.words, values: ["door.contact": 0, "climate.humidity": 58, "mic.use": 0])
    }

    func testTriggers() {
        let sections = choices(.trigger).sections
        XCTAssertEqual(sections.map(\.title), ["Time and people", "This Mac", "Bathroom", "Hall", "Office"])
        XCTAssertEqual(sections[1].items.map(\.title), ["Studio Microphone"])
        XCTAssertEqual(sections[2].items.map(\.detail), ["58%"])
        XCTAssertEqual(sections[3].items.map(\.title), ["Front door", "Hall light", "Hall motion"])
    }

    /// A sensor can't be set.
    func testActionsAreScenesAndWhatCanBeSet() {
        XCTAssertEqual(choices(.action).sections.flatMap(\.items).map(\.title), ["Evening", "Hall light"])
    }

    /// For actions only, and only what of them can be set.
    func testGroups() throws {
        var data = DescribeHomes.grouped
        data.devices.append(.init(id: "door", name: "Door", room: "Office", type: ServiceTypes.contactSensor, characteristics: [TestHome.characteristic("door.s", CharacteristicTypes.contactSensorState)]))
        data.groups.append(.init(name: "Sensors", room: nil, devices: ["door"]))
        data.groups.append(.init(name: "Desk", room: "Office", devices: ["desk", "door"]))
        let words = HomeAutomationWords(data: data)
        var choices = HomeAutomationChoices(.action, data: data, words: words, values: [:])
        let groups = try XCTUnwrap(choices.sections.first { $0.title == "Groups" })
        XCTAssertEqual(groups.items.map(\.title), ["Desk", "Mirror", "Office floor lamps", "Spots"])
        XCTAssertEqual(groups.items.map(\.room), ["Office", "Bathroom", "", "Kitchen"])
        XCTAssertEqual(groups.items[0].choice, .devices(ids: ["desk"]))

        choices.query = "kitchen spots"
        XCTAssertEqual(choices.sections.flatMap(\.items).map(\.title), ["Spots"])
        XCTAssertFalse(HomeAutomationChoices(.trigger, data: data, words: words, values: [:]).sections.contains { $0.title == "Groups" })
        XCTAssertFalse(HomeAutomationChoices(.action, data: data, words: words, values: [:], devicesOnly: true).sections.contains { $0.title == "Groups" })
    }

    func testSearchLooksAtRoomsToo() {
        var choices = choices(.trigger)
        choices.query = "hall mot"
        XCTAssertEqual(choices.sections.flatMap(\.items).map(\.title), ["Hall motion"])
        choices.query = "bathroom"
        XCTAssertEqual(choices.sections.flatMap(\.items).map(\.title), ["Bathroom sensor"])
    }
}
