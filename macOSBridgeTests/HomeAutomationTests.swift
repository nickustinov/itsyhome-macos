//
//  HomeAutomationTests.swift
//  macOSBridgeTests
//
//  The home hub's automations as plain data: reading conditions, and saving
//

import XCTest
@testable import macOSBridge

// MARK: - Conditions

final class HomeAutomationPredicateTests: XCTestCase {

    private typealias Condition = HomeAutomation.Condition

    /// Stands in for HomeKit's objects, which don't exist in these tests.
    private final class Stub: NSObject {
        let constant: HomeAutomationPredicateReader.Constant
        init(_ constant: HomeAutomationPredicateReader.Constant) { self.constant = constant }
    }

    private let reader = HomeAutomationPredicateReader(
        keyPaths: .init(characteristic: "characteristic", value: "characteristicValue", people: "presence", sunrise: "sunrise", sunset: "sunset"),
        constant: { ($0 as? Stub)?.constant }
    )

    private func device(_ id: String, _ type: NSComparisonPredicate.Operator, _ value: Any) -> NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates: [
            compare(NSExpression(forKeyPath: "characteristic"), .equalTo, NSExpression(forConstantValue: Stub(.characteristic(id)))),
            compare(NSExpression(forKeyPath: "characteristicValue"), type, NSExpression(forConstantValue: value))
        ])
    }

    private func compare(_ left: NSExpression, _ type: NSComparisonPredicate.Operator, _ right: NSExpression) -> NSPredicate {
        NSComparisonPredicate(leftExpression: left, rightExpression: right, modifier: .direct, type: type)
    }

    private let now = NSExpression(forFunction: "now", arguments: [])

    private func time(_ hour: Int, _ minute: Int = 0) -> NSExpression {
        NSExpression(forConstantValue: DateComponents(hour: hour, minute: minute))
    }

    func testNoPredicateMeansNoCondition() {
        XCTAssertNil(reader.condition(from: nil))
    }

    func testADevicesState() {
        XCTAssertEqual(reader.condition(from: device("lamp", .equalTo, true)), .device(characteristic: "lamp", .equal, 1))
        XCTAssertEqual(reader.condition(from: device("hall", .lessThan, 18.5)), .device(characteristic: "hall", .below, 18.5))
    }

    func testPeople() {
        let predicate = compare(NSExpression(forKeyPath: "presence"), .equalTo, NSExpression(forConstantValue: Stub(.people(.nobodyHome))))
        XCTAssertEqual(reader.condition(from: predicate), .people(.nobodyHome))
    }

    func testATimeWindow() {
        let predicate = compare(now, .between, NSExpression(forAggregate: [time(22), time(6, 30)]))
        XCTAssertEqual(reader.condition(from: predicate), .time(after: .clock(.init(hour: 22, minute: 0)), before: .clock(.init(hour: 6, minute: 30))))
    }

    /// Eve writes two halves, either way round.
    func testTwoHalvesMakeAWindow() {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            device("lamp", .equalTo, 0),
            compare(now, .greaterThan, NSExpression(forConstantValue: Stub(.sun(.sunset, offset: -30)))),
            compare(NSExpression(forKeyPath: "sunrise"), .greaterThan, now)
        ])
        XCTAssertEqual(reader.condition(from: predicate), .all([
            .device(characteristic: "lamp", .equal, 0),
            .time(after: .sun(.sunset, offset: -30), before: .sun(.sunrise, offset: 0))
        ]))
    }

    func testGroupsStayGroups() {
        let either = NSCompoundPredicate(orPredicateWithSubpredicates: [device("a", .equalTo, 1), device("b", .equalTo, 1)])
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [either, NSCompoundPredicate(andPredicateWithSubpredicates: [device("c", .equalTo, 1), device("d", .equalTo, 1)])])
        XCTAssertEqual(reader.condition(from: predicate), .all([
            .any([.device(characteristic: "a", .equal, 1), .device(characteristic: "b", .equal, 1)]),
            .device(characteristic: "c", .equal, 1),
            .device(characteristic: "d", .equal, 1)
        ]))
    }

    /// Apple Home can give the pairs of several devices back as one long list.
    func testOneLongListIsReadAsPairs() {
        let pairs = [device("window", .equalTo, 0), device("door", .equalTo, 0)]
        let halves = pairs.flatMap { ($0 as! NSCompoundPredicate).subpredicates as! [NSPredicate] }
        let window = compare(now, .between, NSExpression(forAggregate: [time(22), time(6, 30)]))
        XCTAssertEqual(reader.condition(from: NSCompoundPredicate(andPredicateWithSubpredicates: [window] + halves)), .all([
            .time(after: .clock(.init(hour: 22, minute: 0)), before: .clock(.init(hour: 6, minute: 30))),
            .device(characteristic: "window", .equal, 0),
            .device(characteristic: "door", .equal, 0)
        ]))
    }

    func testAPairWithSwappedSides() {
        let swapped = NSCompoundPredicate(andPredicateWithSubpredicates: [
            compare(NSExpression(forConstantValue: Stub(.characteristic("heater"))), .equalTo, NSExpression(forKeyPath: "characteristic")),
            compare(NSExpression(forConstantValue: 21), .lessThan, NSExpression(forKeyPath: "characteristicValue"))
        ])
        XCTAssertEqual(reader.condition(from: swapped), .device(characteristic: "heater", .above, 21))
    }

    /// Which value belongs to which device can't be told, so nothing is guessed.
    func testAnUnclearListIsKept() {
        let parts = [device("window", .equalTo, 0), device("door", .equalTo, 1)].map { ($0 as! NSCompoundPredicate).subpredicates as! [NSPredicate] }
        let unclear = NSCompoundPredicate(andPredicateWithSubpredicates: [parts[0][0], parts[1][0], parts[0][1], parts[1][1]])
        XCTAssertEqual(reader.condition(from: unclear), .all([.kept([0]), .kept([1]), .kept([2]), .kept([3])]))
    }

    /// What is kept is found again by its place, so both have to see the same
    /// list: a part moves up when the ones before it become pairs.
    func testAKeptPartIsFoundInTheSameList() throws {
        let strange = NSCompoundPredicate(notPredicateWithSubpredicate: device("a", .equalTo, 1))
        let halves = (device("window", .equalTo, 0) as! NSCompoundPredicate).subpredicates as! [NSPredicate]
        let original = NSCompoundPredicate(andPredicateWithSubpredicates: halves + [strange])
        guard case .all(let parts)? = reader.condition(from: original), case .kept(let path)? = parts.last else { return XCTFail() }
        XCTAssertEqual(reader.regrouped(original).part(at: path), strange)
    }

    /// Reading "or" as "and" would change what it does.
    func testAnOrPairIsNotADevicesState() {
        let parts = (device("a", .equalTo, 1) as! NSCompoundPredicate).subpredicates as! [NSPredicate]
        let condition = reader.condition(from: NSCompoundPredicate(orPredicateWithSubpredicates: parts))
        XCTAssertEqual(condition, .any([.kept([0]), .kept([1])]))
    }

    func testWhatIsNotUnderstoodIsPutBackUntouched() throws {
        let strange = NSCompoundPredicate(notPredicateWithSubpredicate: device("a", .equalTo, 1))
        let original = NSCompoundPredicate(andPredicateWithSubpredicates: [
            device("b", .equalTo, 1),
            NSCompoundPredicate(orPredicateWithSubpredicates: [device("c", .equalTo, 1), strange])
        ])
        let condition = try XCTUnwrap(reader.condition(from: original))
        XCTAssertEqual(condition, .all([
            .device(characteristic: "b", .equal, 1),
            .any([.device(characteristic: "c", .equal, 1), .kept([1, 1])])
        ]))

        // Another part is edited
        guard case .all(var parts) = condition else { return XCTFail() }
        parts[0] = .device(characteristic: "b", .equal, 0)
        let written = try XCTUnwrap(Condition.all(parts).predicate { leaf in
            if case .kept(let path) = leaf { return try XCTUnwrap(original.part(at: path)) }
            guard case .device(let id, _, let value) = leaf else { throw XCTSkip() }
            return device(id, .equalTo, value)
        })
        XCTAssertTrue(written.part(at: [1, 1]) === strange)
        XCTAssertEqual(reader.condition(from: written), .all(parts))
    }

    func testAnEmptyGroupIsNoPredicate() {
        XCTAssertNil(Condition.all([]).predicate { _ in NSPredicate(value: true) })
        XCTAssertNotNil(Condition.any([.people(.iAmHome)]).predicate { _ in NSPredicate(value: true) })
    }

    /// "At 7:00 on 1 May" is more than a time of day.
    func testADateIsNotATimeOfDay() {
        XCTAssertNil(HomeAutomation.ClockTime(DateComponents(month: 5, day: 1, hour: 7)))
        XCTAssertEqual(HomeAutomation.ClockTime(DateComponents(hour: 7)), .init(hour: 7, minute: 0))
    }

    func testItTravelsAsJSON() throws {
        var automation = HomeAutomation()
        automation.triggers = [.sun(.sunset, offset: -15), .device(characteristic: "a", .within(min: 20, max: nil)), .kept(2)]
        automation.condition = .all([.any([.people(.iAmAway), .kept([0, 1])]), .time(after: nil, before: .clock(.init(hour: 9, minute: 5)))])
        automation.actions = [.scene("s"), .set(characteristic: "b", value: 0.5)]
        let change = HomeAutomationChange(original: nil, edited: automation)
        XCTAssertEqual(try JSONDecoder().decode(HomeAutomationChange.self, from: JSONEncoder().encode(change)), change)
    }
}

// MARK: - Saving

@MainActor
final class HomeAutomationSaverTests: XCTestCase {

    private struct Failure: Error {}

    @MainActor
    private final class Store: HomeAutomationStore {
        var log: [String] = []
        var steps: [HomeAutomationStep] = []
        /// The step that fails, once.
        var failing: HomeAutomationStep?
        var failsToAdd = false
        var failsToRemove = false
        var failsToUndo = false

        func add(_ automation: HomeAutomation) async throws {
            log.append("add")
            if failsToAdd { throw Failure() }
        }

        func perform(_ step: HomeAutomationStep) async throws {
            log.append("step")
            steps.append(step)
            if step == failing {
                failing = nil
                throw Failure()
            }
            if failsToUndo, failing == nil { throw Failure() }
        }

        func remove() async throws {
            log.append("remove")
            if failsToRemove { throw Failure() }
        }
    }

    private var original: HomeAutomation {
        var automation = HomeAutomation()
        automation.id = "1"
        automation.name = "Evening"
        automation.triggers = [.sun(.sunset, offset: 0)]
        automation.actions = [.scene("a")]
        return automation
    }

    private func save(_ edited: HomeAutomation, over original: HomeAutomation?, existing: Store? = nil, new: Store? = nil) async -> HomeAutomationSaveError? {
        do {
            try await HomeAutomationSaver.save(.init(original: original, edited: edited), existing: existing, new: new ?? Store())
            return nil
        } catch {
            return error as? HomeAutomationSaveError
        }
    }

    // MARK: New

    func testANewOneIsSwitchedOnLast() async {
        let store = Store()
        let error = await save(original, over: nil, new: store)
        XCTAssertNil(error)
        XCTAssertEqual(store.log, ["add", "step", "step"])
        XCTAssertEqual(store.steps, [.setActions([.scene("a")]), .setEnabled(true)])
    }

    func testAFailedNewOneLeavesNothingBehind() async {
        for step in [HomeAutomationStep.setActions([.scene("a")]), .setEnabled(true)] {
            let store = Store()
            store.failing = step
            let error = await save(original, over: nil, new: store)
            XCTAssertEqual(store.log.last, "remove")
            XCTAssertEqual(error?.isUndone, true)
        }
    }

    // MARK: Edited

    func testOnlyWhatChangedIsWritten() async {
        var edited = original
        edited.name = "Late evening"
        edited.turnOffAfter = 300
        let store = Store()
        let error = await save(edited, over: original, existing: store)
        XCTAssertNil(error)
        XCTAssertEqual(store.steps, [.rename("Late evening"), .setTurnOffAfter(300)])
        XCTAssertEqual(HomeAutomationSaver.steps(from: original, to: original), [])
    }

    func testAFailedEditIsTakenBack() async {
        var edited = original
        edited.name = "Late evening"
        edited.condition = .people(.someoneHome)
        edited.actions = [.scene("b")]
        let store = Store()
        store.failing = .setActions([.scene("b")])
        let error = await save(edited, over: original, existing: store)
        XCTAssertEqual(error?.isUndone, true)
        XCTAssertEqual(store.steps.suffix(3), [.setActions([.scene("a")]), .setCondition(nil), .rename("Evening")])
    }

    func testItSaysWhenTakingBackFailsToo() async {
        var edited = original
        edited.name = "Late evening"
        let store = Store()
        store.failing = .rename("Late evening")
        store.failsToUndo = true
        let error = await save(edited, over: original, existing: store)
        XCTAssertEqual(error?.isUndone, false)
    }

    // MARK: Timers

    func testATimerKeepsItsKindForANewTime() {
        var timer = original
        timer.isTimer = true
        timer.triggers = [.time(.init(hour: 7, minute: 0))]
        var edited = timer
        edited.triggers = [.time(.init(hour: 8, minute: 0))]
        edited.name = "Morning"
        XCTAssertFalse(HomeAutomationSaver.needsReplacing(timer, with: edited))

        edited.condition = .people(.someoneHome)
        XCTAssertTrue(HomeAutomationSaver.needsReplacing(timer, with: edited))
        XCTAssertFalse(HomeAutomationSaver.needsReplacing(original, with: edited))
    }

    func testATimerIsRemovedOnlyOnceItsReplacementIsThere() async {
        var timer = original
        timer.isTimer = true
        var edited = timer
        edited.triggers = [.sun(.sunrise, offset: 0)]

        let old = Store(), new = Store()
        new.failing = .setEnabled(true)
        _ = await save(edited, over: timer, existing: old, new: new)
        XCTAssertEqual(old.log, [])
        XCTAssertEqual(new.log.last, "remove")

        let replacement = Store()
        let error = await save(edited, over: timer, existing: old, new: replacement)
        XCTAssertNil(error)
        XCTAssertEqual(old.log, ["remove"])
    }

    func testTakenNamesGetANumber() {
        XCTAssertEqual("Evening".numbered(avoiding: ["Morning"]), "Evening")
        XCTAssertEqual("Evening".numbered(avoiding: ["Evening", "Evening 2"]), "Evening 3")
    }
}
