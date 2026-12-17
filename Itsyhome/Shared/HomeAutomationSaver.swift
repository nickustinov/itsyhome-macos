//
//  HomeAutomationSaver.swift
//  Itsyhome
//
//  Saves an automation in steps, and takes them back when one fails: HomeKit
//  has no way to save everything at once
//

import Foundation

/// One change to a saved automation. Each sets a whole part, so doing it again
/// with the old value undoes it.
enum HomeAutomationStep: Equatable {
    case rename(String)
    case setTriggers([HomeAutomation.Trigger])
    case setCondition(HomeAutomation.Condition?)
    case setWeekdays([Int])
    case setTurnOffAfter(Int?)
    case setRunsOnce(Bool)
    case setActions([HomeAutomation.Action])
    case setEnabled(Bool)
}

/// An automation in HomeKit.
@MainActor
protocol HomeAutomationStore {
    /// Adds it switched off, with its triggers, conditions and repeat but
    /// without actions.
    func add(_ automation: HomeAutomation) async throws
    func perform(_ step: HomeAutomationStep) async throws
    /// Removes it together with the scene that holds its actions.
    func remove() async throws
}

struct HomeAutomationSaveError: Error {
    let reason: Error
    /// Whether everything is as it was before saving.
    let isUndone: Bool
}

@MainActor
enum HomeAutomationSaver {

    /// - Parameters:
    ///   - existing: the automation to change.
    ///   - new: a place for a new one, also used to replace a timer.
    static func save(_ change: HomeAutomationChange, existing: HomeAutomationStore?, new: HomeAutomationStore) async throws {
        guard let original = change.original, let existing else {
            return try await create(change.edited, in: new)
        }
        guard needsReplacing(original, with: change.edited) else {
            return try await update(original, to: change.edited, in: existing)
        }
        try await create(change.edited, in: new)
        do {
            try await existing.remove()
        } catch {
            throw HomeAutomationSaveError(reason: error, isUndone: await isDone { try await new.remove() })
        }
    }

    // MARK: - New

    private static func create(_ automation: HomeAutomation, in store: HomeAutomationStore) async throws {
        do {
            try await store.add(automation)
            try await store.perform(.setActions(automation.actions))
            if automation.runsOnce {
                try await store.perform(.setRunsOnce(true))
            }
            if automation.isEnabled {
                try await store.perform(.setEnabled(true))
            }
        } catch {
            throw HomeAutomationSaveError(reason: error, isUndone: await isDone { try await store.remove() })
        }
    }

    // MARK: - Edited

    private static func update(_ original: HomeAutomation, to edited: HomeAutomation, in store: HomeAutomationStore) async throws {
        var started: [HomeAutomationStep] = []
        do {
            for step in steps(from: original, to: edited) {
                started.append(step)
                try await store.perform(step)
            }
        } catch {
            var isUndone = true
            for step in started.reversed() {
                let undo = undoing(step, original)
                let done = await isDone { try await store.perform(undo) }
                isUndone = isUndone && done
            }
            throw HomeAutomationSaveError(reason: error, isUndone: isUndone)
        }
    }

    nonisolated static func steps(from original: HomeAutomation, to edited: HomeAutomation) -> [HomeAutomationStep] {
        var steps: [HomeAutomationStep] = []
        if edited.name != original.name { steps.append(.rename(edited.name)) }
        if edited.triggers != original.triggers { steps.append(.setTriggers(edited.triggers)) }
        if edited.condition != original.condition { steps.append(.setCondition(edited.condition)) }
        if edited.weekdays != original.weekdays { steps.append(.setWeekdays(edited.weekdays)) }
        if edited.actions != original.actions { steps.append(.setActions(edited.actions)) }
        if edited.turnOffAfter != original.turnOffAfter { steps.append(.setTurnOffAfter(edited.turnOffAfter)) }
        if edited.runsOnce != original.runsOnce { steps.append(.setRunsOnce(edited.runsOnce)) }
        if edited.isEnabled != original.isEnabled { steps.append(.setEnabled(edited.isEnabled)) }
        return steps
    }

    private static func undoing(_ step: HomeAutomationStep, _ original: HomeAutomation) -> HomeAutomationStep {
        switch step {
        case .rename: return .rename(original.name)
        case .setTriggers: return .setTriggers(original.triggers)
        case .setCondition: return .setCondition(original.condition)
        case .setWeekdays: return .setWeekdays(original.weekdays)
        case .setTurnOffAfter: return .setTurnOffAfter(original.turnOffAfter)
        case .setRunsOnce: return .setRunsOnce(original.runsOnce)
        case .setActions: return .setActions(original.actions)
        case .setEnabled: return .setEnabled(original.isEnabled)
        }
    }

    /// A timer can't have more than one time and one weekday, so it's made
    /// anew as the other kind.
    nonisolated static func needsReplacing(_ original: HomeAutomation, with edited: HomeAutomation) -> Bool {
        guard original.isTimer else { return false }
        if edited.condition != nil || edited.turnOffAfter != original.turnOffAfter || edited.runsOnce != original.runsOnce { return true }
        if edited.weekdays != original.weekdays { return true }
        guard edited.triggers != original.triggers else { return false }
        if edited.triggers.count == 1, case .time = edited.triggers[0] { return false }
        return true
    }

    private static func isDone(_ work: () async throws -> Void) async -> Bool {
        do {
            try await work()
            return true
        } catch {
            return false
        }
    }
}

// MARK: - Names

extension String {
    /// HomeKit refuses a name that is taken: "Evening", then "Evening 2".
    func numbered(avoiding taken: Set<String>) -> String {
        guard taken.contains(self) else { return self }
        return (2...).lazy.map { "\(self) \($0)" }.first { !taken.contains($0) } ?? self
    }
}
