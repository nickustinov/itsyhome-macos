//
//  DescribeEditorTests.swift
//  macOSBridgeTests
//
//  Describing an automation in the editor: what becomes a row, what is asked,
//  and taking it back
//

import XCTest
@testable import macOSBridge

/// Never answers, so only what the words say plainly is read.
private struct SilentModel: DescriberModel {
    func cut(_ sentence: String) async throws -> SentenceCut { throw DescriberRefusal() }
    func choose(_ words: String, from options: [String], isAction: Bool) async throws -> String { throw DescriberRefusal() }
}

/// Hears what it's told to.
private final class PlayedWriter: SpeechWriter {

    var error: Error?
    /// As if a language is being downloaded.
    var isWaiting = false
    private(set) var isStarted = false
    private(set) var isStopped = false
    private var onText: ((String) -> Void)?

    func start(onListening: @escaping @MainActor () -> Void, onText: @escaping @MainActor (String) -> Void) async throws {
        isStarted = true
        while isWaiting { await Task.yield() }
        if Task.isCancelled { throw DictationError.noMicrophone }
        if let error { throw error }
        self.onText = { text in MainActor.assumeIsolated { onText(text) } }
        await onListening()
    }

    func stop() async { isStopped = true }
    func hear(_ text: String) { onText?(text) }
}

final class DescribeEditorTests: XCTestCase {

    private var saved: [HomeAutomationChange] = []

    private func editor(_ automation: HomeAutomation? = nil, home: HomeAutomationData = DescribeHomes.english, writer: SpeechWriter? = nil) -> HomeAutomationEditorPanel {
        HomeAutomationEditorPanel(
            draft: HomeAutomationDraft(automation, data: home, words: HomeAutomationWords(data: home, macName: "Studio")),
            client: HomeAutomationClient(
                load: { home },
                save: { change, completion in
                    self.saved.append(change)
                    completion(nil)
                },
                delete: { _, completion in completion(nil) },
                run: { _, completion in completion(nil) }
            ),
            session: DescribeSession(model: SilentModel()),
            writer: writer
        )
    }

    private func wait(for condition: @escaping () -> Bool, file: StaticString = #filePath, line: UInt = #line) {
        let end = Date().addingTimeInterval(3)
        while !condition(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    private func say(_ sentence: String, in editor: HomeAutomationEditorPanel) {
        editor.describe(sentence)
        wait { editor.describeField?.state == .idle }
    }

    private func doubts(_ card: SettingsCardView) -> [DoubtRow] {
        card.rows.compactMap { $0 as? DoubtRow }
    }

    private func answer(_ title: String, _ row: DoubtRow) throws {
        try XCTUnwrap(row.buttons.first { $0.title == title }, title).performClick(nil)
    }

    // MARK: - Rows

    func testASentenceBecomesRows() {
        let editor = editor()
        say("When the front door opens after sunset, turn on the hall light for 5 minutes", in: editor)
        XCTAssertEqual(editor.summaryLabel.stringValue, "Front door opens · Only if after sunset\n→ Hall light on, off after \(HomeAutomationWords.duration(300))")
        XCTAssertEqual(editor.sentenceView.sentence, "When the front door opens after sunset, turn on the hall light for 5 minutes")
        XCTAssertEqual(editor.describeField?.field.stringValue, "")
        XCTAssertTrue(editor.saveButton.isEnabled)
    }

    func testASavedOneCanBeChanged() {
        let automation = TestHome.automation(triggers: [.device(characteristic: "door.s", .becomes(1))], actions: [.set(characteristic: "hall.on", value: 1)])
        let editor = editor(automation)
        say("only on weekdays", in: editor)
        say("also turn on the kitchen light", in: editor)
        editor.saveTapped()
        XCTAssertEqual(saved.first?.original, automation)
        XCTAssertEqual(saved.first?.edited.weekdays, [2, 3, 4, 5, 6])
        XCTAssertEqual(saved.first?.edited.actions, [.set(characteristic: "hall.on", value: 1), .set(characteristic: "kitchen.on", value: 1)])
    }

    // MARK: - Questions

    /// The time that wasn't said can be chosen, or said.
    func testEveryMorningNeedsATime() throws {
        let editor = editor(home: DescribeHomes.villa)
        say("Every morning, turn all heaters on", in: editor)
        let row = try XCTUnwrap(doubts(editor.triggersCard).first)
        XCTAssertEqual(row.messageLabel.stringValue, "“Every morning” – at what time?")
        XCTAssertEqual(row.buttons.count, 5)
        XCTAssertFalse(editor.saveButton.isEnabled)
        row.buttons[1].performClick(nil)
        XCTAssertTrue(doubts(editor.triggersCard).isEmpty)
        XCTAssertTrue(editor.saveButton.isEnabled)
        XCTAssertEqual(editor.draft.automation.triggers, [.time(.init(hour: 7, minute: 0))])

        let other = self.editor(home: DescribeHomes.villa)
        say("Every morning, turn all heaters on", in: other)
        say("at 6:30", in: other)
        XCTAssertTrue(doubts(other.triggersCard).isEmpty)
        XCTAssertEqual(other.draft.automation.triggers, [.time(.init(hour: 6, minute: 30))])
    }

    func testAnAnswerDoesNotNameThemAll() throws {
        let editor = editor(home: DescribeHomes.villa)
        say("turn off the yard", in: editor)
        let row = try XCTUnwrap(doubts(editor.actionsCard).first)
        XCTAssertEqual(row.buttons.first?.title, "Palm Left off, Palm Right off, Tree 1 off and 4 more")
    }

    /// What isn't clear is asked where it belongs, and nothing is saved before.
    func testAQuestionHasToBeAnswered() throws {
        let editor = editor()
        say("if it rains at 8, close the living room blinds", in: editor)
        let row = try XCTUnwrap(doubts(editor.conditionsCard).first ?? doubts(editor.triggersCard).first)
        XCTAssertFalse(editor.saveButton.isEnabled)

        try answer("Leave out", row)
        XCTAssertTrue(editor.saveButton.isEnabled)
        XCTAssertEqual(doubts(editor.conditionsCard) + doubts(editor.triggersCard), [])
        XCTAssertEqual(editor.draft.automation.triggers, [.time(.init(hour: 8, minute: 0))])
    }

    func testChoosingOneOfSeveral() throws {
        let editor = editor(home: DescribeHomes.messy)
        say("at 7 turn the light on", in: editor)
        let row = try XCTUnwrap(doubts(editor.actionsCard).first)
        XCTAssertEqual(row.buttons.map(\.title), ["Light (Kitchen)", "Light (Bedroom)", "Light (Bathroom)", "All of them", "Leave out"])
        XCTAssertEqual(editor.draft.automation.actions, [])

        try answer("Light (Bedroom)", row)
        XCTAssertEqual(editor.draft.automation.actions, [.set(characteristic: "l2.on", value: 1)])
        XCTAssertTrue(editor.saveButton.isEnabled)
    }

    /// The question can be answered in words too.
    func testAnsweringInWords() {
        let editor = editor(home: DescribeHomes.messy)
        say("at 7 turn the light on", in: editor)
        say("the one in the kitchen", in: editor)
        XCTAssertEqual(editor.draft.automation.actions, [.set(characteristic: "l1.on", value: 1)])
        XCTAssertEqual(doubts(editor.actionsCard), [])
    }

    /// It's in the automation already, and only has to be looked at.
    func testANoteIsOnlyRead() throws {
        let editor = editor()
        say("at sunset turn the hall light red", in: editor)
        XCTAssertEqual(editor.draft.automation.actions, [.set(characteristic: "hall.on", value: 1)])
        let row = try XCTUnwrap(doubts(editor.actionsCard).first)
        XCTAssertEqual(row.buttons.map(\.title), ["OK"])
        try answer("OK", row)
        XCTAssertTrue(editor.saveButton.isEnabled)
    }

    /// "and" belongs to neither half.
    func testAQuestionQuotesItsOwnWords() throws {
        let editor = editor()
        say("at sunset turn the hall light red and switch on the office light", in: editor)
        let row = try XCTUnwrap(doubts(editor.actionsCard).first)
        XCTAssertTrue(row.messageLabel.stringValue.contains("“turn the hall light red”"), row.messageLabel.stringValue)
    }

    /// What was left out became nothing, so it has no colour either.
    func testLeavingOutTakesTheColourAway() throws {
        let editor = editor()
        say("at 7 turn on the hall light if it rains", in: editor)
        let row = try XCTUnwrap(doubts(editor.conditionsCard).first)
        XCTAssertEqual(editor.session?.parts.count, 3)
        try answer("Leave out", row)
        XCTAssertEqual(editor.session?.parts.map(\.words), ["at 7", "turn on the hall light"])
    }

    /// The sheet makes room for a question, as far as the screen allows (CI's
    /// is short), and takes it back afterwards.
    func testTheSheetFollowsTheQuestion() throws {
        let editor = editor()
        let sheet = editor.makeSheet()
        say("at 7 turn on the hall light", in: editor)
        sheet.layoutIfNeeded()
        let height = sheet.frame.height, top = sheet.frame.maxY, name = editor.nameField.superview!.frame.height
        say("only if it rains", in: editor)
        sheet.layoutIfNeeded()
        let content = try XCTUnwrap(sheet.contentView).frame.height
        let grew = sheet.frame.height > height + 30, atScreenLimit = content >= HomeAutomationEditorPanel.tallestContent(of: sheet) - 1
        XCTAssertTrue(grew || atScreenLimit, "from \(height) to \(sheet.frame.height)")

        try answer("Leave out", try XCTUnwrap(doubts(editor.conditionsCard).first))
        sheet.layoutIfNeeded()
        XCTAssertEqual(sheet.frame.height, height)
        XCTAssertEqual(sheet.frame.maxY, top)
        XCTAssertEqual(editor.nameField.superview!.frame.height, name)
    }

    // MARK: - Taking it back

    func testUndo() throws {
        let editor = editor()
        say("at 7 turn on the hall light", in: editor)
        say("only on weekdays", in: editor)
        let undo = try XCTUnwrap(buttons(in: editor).first { $0.attributedTitle.string == "Undo" })
        undo.performClick(nil)
        XCTAssertEqual(editor.draft.automation.weekdays, [])
        XCTAssertEqual(editor.describeField?.field.stringValue, "only on weekdays")
        XCTAssertEqual(editor.sentenceView.sentence, "at 7 turn on the hall light")

        undo.performClick(nil)
        XCTAssertTrue(editor.draft.isEmpty)
        XCTAssertTrue(editor.sentenceView.isHiddenOrHasHiddenAncestor)
    }

    private func buttons(in view: NSView) -> [TextButton] {
        view.subviews.flatMap { (($0 as? TextButton).map { [$0] } ?? []) + buttons(in: $0) }
    }

    // MARK: - Speaking

    func testSpeaking() throws {
        let writer = PlayedWriter()
        let editor = editor(writer: writer)
        let field = try XCTUnwrap(editor.describeField)
        field.microphoneButton.performClick(nil)
        wait { field.state == .listening }
        writer.hear("At seven")
        writer.hear("At 7 turn on the hall light")
        XCTAssertEqual(field.field.stringValue, "At 7 turn on the hall light")

        // A second click ends it and reads the sentence
        field.microphoneButton.performClick(nil)
        wait { !editor.draft.isEmpty }
        XCTAssertTrue(writer.isStopped)
        XCTAssertEqual(editor.draft.automation.triggers, [.time(.init(hour: 7, minute: 0))])
    }

    /// The microphone doesn't stay on when nobody says anything.
    func testSilenceEndsIt() throws {
        let writer = PlayedWriter()
        let field = DescribeField(placeholder: "", hint: "", writer: writer, patience: 0.1)
        field.onSubmit = { _ in XCTFail("Nothing was said") }
        field.microphoneButton.performClick(nil)
        wait { field.state == .listening }
        wait { field.state == .idle }
        XCTAssertTrue(writer.isStopped)
    }

    func testClosingEndsIt() throws {
        let writer = PlayedWriter()
        let editor = editor(writer: writer)
        let sheet = editor.makeSheet()
        let field = try XCTUnwrap(editor.describeField)
        field.microphoneButton.performClick(nil)
        wait { field.state == .listening }
        sheet.contentView = nil
        wait { writer.isStopped }
    }

    /// What still comes back from a cancelled start changes nothing.
    func testCancellingWhileItGetsReady() throws {
        let writer = PlayedWriter()
        writer.isWaiting = true
        let field = DescribeField(placeholder: "", hint: "Hint", writer: writer)
        field.microphoneButton.performClick(nil)
        wait { field.state == .preparing && writer.isStarted }
        field.microphoneButton.performClick(nil)
        wait { field.state == .idle && writer.isStopped }
        writer.isWaiting = false
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertEqual(field.state, .idle)
        XCTAssertEqual(field.statusLabel.stringValue, "Hint")
    }

    func testWithoutAccessToTheMicrophone() throws {
        let writer = PlayedWriter()
        writer.error = DictationError.noMicrophoneAccess
        let editor = editor(writer: writer)
        let field = try XCTUnwrap(editor.describeField)
        field.microphoneButton.performClick(nil)
        wait { field.state == .idle && field.statusLabel.stringValue.contains("System Settings") }
    }

    func testAMacThatCannotListenHasNoButton() throws {
        XCTAssertTrue(try XCTUnwrap(editor().describeField).microphoneButton.isHidden)
    }

    // MARK: - Examples

    /// They name devices of this home.
    func testExamples() {
        let home = DescribeHomes.english
        XCTAssertEqual(DescribeIt.examples(home, HomeAutomationWords(data: home, macName: "Studio")), [
            "When Front door opens after sunset, turn on Hall light for 5 minutes",
            "When my Mac's microphone is on, turn Office light red"
        ])
        XCTAssertEqual(DescribeIt.examples(.init(), HomeAutomationWords(data: .init())), [])
    }
}
