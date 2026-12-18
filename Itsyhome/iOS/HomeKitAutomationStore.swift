//
//  HomeKitAutomationStore.swift
//  Itsyhome
//
//  Writes an automation to HomeKit, one step at a time
//

import Foundation
import HomeKit

enum HomeKitAutomationError: LocalizedError {
    /// A device, scene or automation that is no longer in the home.
    case notFound

    var errorDescription: String? {
        HMError(.notFound).localizedDescription
    }
}

@MainActor
final class HomeKitAutomationStore: HomeAutomationStore {

    private let home: HMHome
    private let actionsName: String
    private var trigger: HMTrigger?
    /// What another app made and this one can't show, from before any change.
    private let keptEvents: [HMEvent]
    private let keptPredicate: NSPredicate?
    private let keptEnds: [HMEvent]

    /// - Parameters:
    ///   - trigger: nil for a new automation.
    ///   - actionsName: for the scene that will hold its actions.
    init(home: HMHome, trigger: HMTrigger? = nil, keptFrom original: HMTrigger? = nil, actionsName: String = "") {
        self.home = home
        self.actionsName = actionsName
        self.trigger = trigger
        let event = (trigger ?? original) as? HMEventTrigger
        keptEvents = event?.events ?? []
        keptPredicate = event?.predicate.map(HomeKitAutomationReader.predicateReader.regrouped)
        keptEnds = event?.endEvents.filter { !($0 is HMDurationEvent) } ?? []
    }

    // MARK: - Steps

    func add(_ automation: HomeAutomation) async throws {
        let trigger = HMEventTrigger(
            name: automation.name.numbered(avoiding: Set(home.triggers.map(\.name))),
            events: try automation.triggers.map(event),
            end: ends(automation.turnOffAfter),
            recurrences: recurrences(automation.weekdays),
            predicate: try predicate(automation.condition)
        )
        try await home.addTrigger(trigger)
        self.trigger = trigger
    }

    func perform(_ step: HomeAutomationStep) async throws {
        guard let trigger else { throw HomeKitAutomationError.notFound }
        switch step {
        case .rename(let name):
            try await trigger.updateName(name)
        case .setEnabled(let isEnabled):
            try await trigger.enable(isEnabled)
        case .setActions(let actions):
            try await setActions(actions, of: trigger)
        case .setTriggers(let triggers):
            if let timer = trigger as? HMTimerTrigger {
                try await setTime(triggers, of: timer)
            } else {
                try await eventTrigger().updateEvents(triggers.map(event))
            }
        case .setCondition(let condition):
            try await eventTrigger().updatePredicate(predicate(condition))
        case .setWeekdays(let weekdays):
            try await eventTrigger().updateRecurrences(recurrences(weekdays))
        case .setTurnOffAfter(let seconds):
            try await eventTrigger().updateEndEvents(ends(seconds))
        case .setRunsOnce(let runsOnce):
            try await eventTrigger().updateExecuteOnce(runsOnce)
        }
    }

    func remove() async throws {
        guard let trigger else { return } // it was never added
        let holders = trigger.actionSets.filter { home.isRegistered($0) && !home.isShared($0, besides: trigger) }
        try await home.removeTrigger(trigger)
        self.trigger = nil
        for holder in holders {
            try await removeHolder(holder)
        }
    }

    private func eventTrigger() throws -> HMEventTrigger {
        guard let event = trigger as? HMEventTrigger else { throw HomeKitAutomationError.notFound }
        return event
    }

    /// A timer fires on a date: the next time it's that time of day.
    private func setTime(_ triggers: [HomeAutomation.Trigger], of timer: HMTimerTrigger) async throws {
        guard case .time(let time) = triggers.first else { throw HomeKitAutomationError.notFound }
        var components = time.components
        if timer.recurrence != nil, timer.recurrence?.day != 1 {
            components.weekday = Calendar.current.component(.weekday, from: timer.fireDate)
        }
        guard let date = Calendar.current.nextDate(after: Date(), matching: components, matchingPolicy: .nextTime) else {
            throw HomeKitAutomationError.notFound
        }
        try await timer.updateFireDate(date)
    }

    // MARK: - Triggers and conditions

    private func characteristic(_ id: String) throws -> HMCharacteristic {
        for accessory in home.accessories {
            for service in accessory.services {
                if let found = service.characteristics.first(where: { $0.uniqueIdentifier.uuidString == id }) {
                    return found
                }
            }
        }
        throw HomeKitAutomationError.notFound
    }

    private func event(_ trigger: HomeAutomation.Trigger) throws -> HMEvent {
        switch trigger {
        case .time(let time):
            return HMCalendarEvent(fire: time.components)
        case .sun(let event, let offset):
            return sun(event, offset: offset)
        case .people(let movement):
            return presence(movement)
        case .device(let id, let change):
            let characteristic = try characteristic(id)
            switch change {
            case .any:
                return HMCharacteristicEvent<NSCopying>(characteristic: characteristic, triggerValue: nil)
            case .becomes(let value):
                return HMCharacteristicEvent<NSCopying>(characteristic: characteristic, triggerValue: characteristic.number(value))
            case .within(let min, let max):
                return HMCharacteristicThresholdRangeEvent(characteristic: characteristic, thresholdRange: try range(min, max, of: characteristic))
            }
        case .kept(let index):
            guard keptEvents.indices.contains(index) else { throw HomeKitAutomationError.notFound }
            return keptEvents[index]
        }
    }

    private func range(_ min: Double?, _ max: Double?, of characteristic: HMCharacteristic) throws -> HMNumberRange {
        switch (min.map(characteristic.number), max.map(characteristic.number)) {
        case (let min?, let max?): return HMNumberRange(minValue: min, maxValue: max)
        case (let min?, nil): return HMNumberRange(minValue: min)
        case (nil, let max?): return HMNumberRange(maxValue: max)
        case (nil, nil): throw HomeKitAutomationError.notFound
        }
    }

    private func sun(_ event: HomeAutomation.SunEvent, offset: Int) -> HMSignificantTimeEvent {
        HMSignificantTimeEvent(
            significantEvent: event == .sunrise ? .sunrise : .sunset,
            offset: offset == 0 ? nil : DateComponents(hour: offset / 60, minute: offset % 60)
        )
    }

    private func presence(_ movement: HomeAutomation.Movement) -> HMPresenceEvent {
        switch movement {
        case .firstArrives: return HMPresenceEvent(presenceEventType: .firstEntry, presenceUserType: .homeUsers)
        case .lastLeaves: return HMPresenceEvent(presenceEventType: .lastExit, presenceUserType: .homeUsers)
        case .anyoneArrives: return HMPresenceEvent(presenceEventType: .everyEntry, presenceUserType: .homeUsers)
        case .anyoneLeaves: return HMPresenceEvent(presenceEventType: .everyExit, presenceUserType: .homeUsers)
        case .iArrive: return HMPresenceEvent(presenceEventType: .everyEntry, presenceUserType: .currentUser)
        case .iLeave: return HMPresenceEvent(presenceEventType: .everyExit, presenceUserType: .currentUser)
        }
    }

    private func presence(_ presence: HomeAutomation.Presence) -> HMPresenceEvent {
        switch presence {
        case .someoneHome: return HMPresenceEvent(presenceEventType: .atHome, presenceUserType: .homeUsers)
        case .nobodyHome: return HMPresenceEvent(presenceEventType: .notAtHome, presenceUserType: .homeUsers)
        case .iAmHome: return HMPresenceEvent(presenceEventType: .atHome, presenceUserType: .currentUser)
        case .iAmAway: return HMPresenceEvent(presenceEventType: .notAtHome, presenceUserType: .currentUser)
        }
    }

    private func recurrences(_ weekdays: [Int]) -> [DateComponents]? {
        weekdays.isEmpty ? nil : weekdays.map { DateComponents(weekday: $0) }
    }

    private func ends(_ seconds: Int?) -> [HMEvent] {
        keptEnds + (seconds.map { [HMDurationEvent(duration: TimeInterval($0))] } ?? [])
    }

    private func predicate(_ condition: HomeAutomation.Condition?) throws -> NSPredicate? {
        try condition?.predicate { leaf in
            switch leaf {
            case .people(let presence):
                return HMEventTrigger.predicateForEvaluatingTrigger(withPresence: self.presence(presence))
            case .device(let id, let comparison, let value):
                let characteristic = try self.characteristic(id)
                return HMEventTrigger.predicateForEvaluatingTrigger(
                    characteristic,
                    relatedBy: self.operatorType(comparison),
                    toValue: characteristic.number(value)
                )
            case .time(let after, let before):
                return try self.timePredicate(after: after, before: before)
            case .kept(let path):
                guard let part = self.keptPredicate?.part(at: path) else { throw HomeKitAutomationError.notFound }
                return part
            case .all, .any:
                throw HomeKitAutomationError.notFound // groups are never leaves
            }
        }
    }

    private func operatorType(_ comparison: HomeAutomation.Comparison) -> NSComparisonPredicate.Operator {
        switch comparison {
        case .equal: return .equalTo
        case .notEqual: return .notEqualTo
        case .above: return .greaterThan
        case .atLeast: return .greaterThanOrEqualTo
        case .below: return .lessThan
        case .atMost: return .lessThanOrEqualTo
        }
    }

    /// As one "between" where HomeKit has one, which also works past midnight.
    private func timePredicate(after: HomeAutomation.Moment?, before: HomeAutomation.Moment?) throws -> NSPredicate {
        switch (after, before) {
        case (.clock(let start)?, .clock(let end)?):
            return HMEventTrigger.predicateForEvaluatingTriggerOccurringBetweenDate(with: start.components, secondDateWith: end.components)
        case (.sun(let start, let startOffset)?, .sun(let end, let endOffset)?):
            return HMEventTrigger.predicate(
                forEvaluatingTriggerOccurringBetweenSignificantEvent: sun(start, offset: startOffset),
                secondSignificantEvent: sun(end, offset: endOffset)
            )
        default:
            let halves = [after.map { predicate(after: $0) }, before.map { predicate(before: $0) }].compactMap { $0 }
            guard let first = halves.first else { throw HomeKitAutomationError.notFound }
            return halves.count == 1 ? first : NSCompoundPredicate(andPredicateWithSubpredicates: halves)
        }
    }

    private func predicate(after moment: HomeAutomation.Moment) -> NSPredicate {
        switch moment {
        case .clock(let time): return HMEventTrigger.predicateForEvaluatingTrigger(occurringAfter: time.components)
        case .sun(let event, let offset): return HMEventTrigger.predicateForEvaluatingTriggerOccurring(afterSignificantEvent: sun(event, offset: offset))
        }
    }

    private func predicate(before moment: HomeAutomation.Moment) -> NSPredicate {
        switch moment {
        case .clock(let time): return HMEventTrigger.predicateForEvaluatingTrigger(occurringBefore: time.components)
        case .sun(let event, let offset): return HMEventTrigger.predicateForEvaluatingTriggerOccurring(beforeSignificantEvent: sun(event, offset: offset))
        }
    }

    // MARK: - Actions

    /// Scenes are attached as they are. Settings of single devices need a scene
    /// to hold them: Apple keeps its hidden kind to itself.
    private func setActions(_ actions: [HomeAutomation.Action], of trigger: HMTrigger) async throws {
        var sceneIds: [String] = []
        var settings: [(HMCharacteristic, NSNumber)] = []
        for action in actions {
            switch action {
            case .scene(let id):
                sceneIds.append(id)
            case .set(let id, let value):
                let characteristic = try characteristic(id)
                settings.append((characteristic, characteristic.number(value)))
            }
        }

        let holders = trigger.actionSets.filter(home.holdsActions)
        // One that another automation uses stays as it is, and this one gets
        // its own
        let shared = holders.filter { home.isShared($0, besides: trigger) }
        let attached = trigger.actionSets.filter { !home.holdsActions($0) }
        for actionSet in attached where !sceneIds.contains(actionSet.uniqueIdentifier.uuidString) {
            try await trigger.removeActionSet(actionSet)
        }
        for id in sceneIds where !attached.contains(where: { $0.uniqueIdentifier.uuidString == id }) {
            guard let scene = home.actionSets.first(where: { $0.uniqueIdentifier.uuidString == id }) else { throw HomeKitAutomationError.notFound }
            try await trigger.addActionSet(scene)
        }

        try await set(settings, in: holders.filter { !shared.contains($0) }, of: trigger)
        for actionSet in shared {
            try await trigger.removeActionSet(actionSet)
        }
    }

    private func set(_ settings: [(HMCharacteristic, NSNumber)], in holders: [HMActionSet], of trigger: HMTrigger) async throws {
        var missing = settings
        for holder in holders {
            for case let action as HMCharacteristicWriteAction<NSCopying> in holder.actions {
                let id = action.characteristic.uniqueIdentifier
                if let index = missing.firstIndex(where: { $0.0.uniqueIdentifier == id }) {
                    if (action.targetValue as? NSNumber) != missing[index].1 {
                        try await action.updateTargetValue(missing[index].1)
                    }
                    missing.remove(at: index)
                } else {
                    try await holder.removeAction(action)
                }
            }
        }
        if !missing.isEmpty {
            let holder: HMActionSet
            if let existing = holders.first {
                holder = existing
            } else {
                holder = try await addHolder()
            }
            for (characteristic, value) in missing {
                try await holder.addAction(HMCharacteristicWriteAction<NSCopying>(characteristic: characteristic, targetValue: value))
            }
            if !holders.contains(holder) {
                try await trigger.addActionSet(holder)
            }
        }
        for holder in holders where holder.actions.isEmpty {
            try await trigger.removeActionSet(holder)
            if home.isRegistered(holder) {
                try await removeHolder(holder)
            }
        }
    }

    private func addHolder() async throws -> HMActionSet {
        let holder = try await home.addActionSet(named: actionsName.numbered(avoiding: Set(home.actionSets.map(\.name))))
        AutomationSceneRegistry.shared.register(id: holder.uniqueIdentifier.uuidString, name: holder.name, home: home.name)
        return holder
    }

    private func removeHolder(_ holder: HMActionSet) async throws {
        let name = holder.name
        try await home.removeActionSet(holder)
        AutomationSceneRegistry.shared.unregister(id: holder.uniqueIdentifier.uuidString, name: name, home: home.name)
    }
}
