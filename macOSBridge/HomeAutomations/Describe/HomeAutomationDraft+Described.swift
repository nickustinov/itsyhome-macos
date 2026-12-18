//
//  HomeAutomationDraft+Described.swift
//  macOSBridge
//
//  Puts what a sentence says into a draft, or changes the draft by it
//

import Foundation

extension HomeAutomationDraft {

    /// What is of the same sort takes the other's place: a time for a time,
    /// one state of a door for another. The rest is added.
    mutating func apply(_ contents: [DescribedPart.Content]) {
        for content in contents {
            switch content {
            case .trigger(let trigger): start(with: trigger)
            case .condition(let condition): require(condition)
            case .actions(let actions):
                for action in actions {
                    switch action {
                    case .scene(let id): addScene(id)
                    case .set(let characteristic, let value): set(characteristic, to: value)
                    }
                }
            case .days(let weekdays, let once): setRepeat(weekdays: weekdays, once: once)
            case .turnOffAfter(let seconds): setTurnOffAfter(seconds)
            case .removal(let removal): remove(removal)
            }
        }
    }

    // MARK: - Triggers

    /// - Note: Of a device there can be two: the door opens or closes.
    private mutating func start(with trigger: HomeAutomation.Trigger) {
        guard !automation.triggers.contains(trigger) else { return }
        if let index = automation.triggers.firstIndex(where: { $0.isTime && trigger.isTime || $0.isPeople && trigger.isPeople }) {
            setTrigger(trigger, at: index)
        } else {
            addTrigger(trigger)
        }
    }

    // MARK: - Conditions

    /// Adds it to what must be true already, also where any one was enough.
    private mutating func require(_ condition: Condition) {
        guard !conditions.contains(condition) else { return }
        if match == .any, conditions.count > 1 {
            let either = Condition.any(conditions)
            conditions.indices.reversed().forEach { removeCondition(at: .init(row: $0)) }
            setMatch(.all)
            addCondition(either)
        }
        if let row = conditions.firstIndex(where: { $0.isSameSort(as: condition) }) {
            setCondition(condition, at: .init(row: row))
        } else {
            addCondition(condition)
        }
    }

    // MARK: - Taking something out

    private mutating func remove(_ removal: DescribedPart.Removal) {
        let characteristics = Set(removal.characteristics)
        if removal.turnOffAfter { setTurnOffAfter(nil) }
        if removal.days { setRepeat(weekdays: [], once: false) }
        unset(removal.characteristics)
        removal.scenes.forEach { remove(.scene(id: $0)) }

        // A time or a person is mostly a condition; without one it's a trigger
        let hadTime = conditions.contains { $0.isTime }, hadPeople = conditions.contains { $0.isPeople }
        for row in conditions.indices.reversed() {
            let isGone = removal.conditions && characteristics.isEmpty || removal.times && conditions[row].isTime || removal.people && conditions[row].isPeople
            guard !isGone, let kept = conditions[row].without(characteristics) else {
                removeCondition(at: .init(row: row))
                continue
            }
            if kept != conditions[row] { setCondition(kept, at: .init(row: row)) }
        }
        for index in automation.triggers.indices.reversed() {
            let trigger = automation.triggers[index]
            let isDevice = { if case .device(let characteristic, _) = trigger { return characteristics.contains(characteristic) } else { return false } }()
            if isDevice || removal.times && !hadTime && trigger.isTime || removal.people && !hadPeople && trigger.isPeople { removeTrigger(at: index) }
        }
    }
}

extension HomeAutomation.Trigger {

    var isTime: Bool {
        switch self {
        case .time, .sun: return true
        default: return false
        }
    }

    fileprivate var isPeople: Bool {
        if case .people = self { return true }
        return false
    }
}

extension HomeAutomation.Condition {

    fileprivate var isTime: Bool {
        if case .time = self { return true }
        return false
    }

    fileprivate var isPeople: Bool {
        if case .people = self { return true }
        return false
    }

    /// Both about the time, about who is home, or about one device.
    fileprivate func isSameSort(as other: Self) -> Bool {
        if case .device(let a, _, _) = self, case .device(let b, _, _) = other { return a == b }
        return isTime && other.isTime || isPeople && other.isPeople
    }

    /// Nil when nothing is left.
    fileprivate func without(_ characteristics: Set<String>) -> Self? {
        func rest(_ parts: [Self]) -> [Self] { parts.compactMap { $0.without(characteristics) } }
        switch self {
        case .device(let characteristic, _, _): return characteristics.contains(characteristic) ? nil : self
        case .all(let parts):
            let left = rest(parts)
            return left.count > 1 ? .all(left) : left.first
        case .any(let parts):
            let left = rest(parts)
            return left.count > 1 ? .any(left) : left.first
        case .time, .people, .kept: return self
        }
    }
}
