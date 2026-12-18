//
//  HomeKitAutomationReader.swift
//  Itsyhome
//
//  Turns HomeKit's triggers and accessories into plain data
//

import Foundation
import HomeKit

struct HomeKitAutomationReader {

    let home: HMHome

    var data: HomeAutomationData {
        HomeAutomationData(
            automations: home.triggers.compactMap(automation),
            devices: home.accessories.flatMap(devices),
            scenes: home.actionSets.filter(isScene).map { .init(id: $0.uniqueIdentifier.uuidString, name: $0.name, actions: $0.actions.compactMap(write)) },
            canEdit: home.homeAccessControl(for: home.currentUser).isAdministrator,
            hub: hub
        )
    }

    private var hub: HomeAutomationData.Hub {
        switch home.homeHubState {
        case .connected: return .connected
        case .disconnected: return .disconnected
        default: return .missing
        }
    }

    private func isScene(_ actionSet: HMActionSet) -> Bool {
        !home.holdsActions(actionSet) && !actionSet.actions.isEmpty
    }

    // MARK: - Automations

    /// Nil for one that HomeKit keeps to itself, such as a camera's: it comes
    /// without events, and the Home app doesn't list it either.
    func automation(_ trigger: HMTrigger) -> HomeAutomation? {
        var automation = HomeAutomation()
        automation.id = trigger.uniqueIdentifier.uuidString
        automation.name = trigger.name
        automation.isEnabled = trigger.isEnabled

        if let timer = trigger as? HMTimerTrigger {
            read(timer, into: &automation)
        } else if let event = trigger as? HMEventTrigger {
            guard !event.events.isEmpty else { return nil }
            read(event, into: &automation)
        } else {
            return nil
        }

        for actionSet in trigger.actionSets {
            if home.holdsActions(actionSet) {
                let writes = actionSet.actions.compactMap(write)
                automation.actions += writes
                automation.keptActionCount += actionSet.actions.count - writes.count
            } else {
                automation.actions.append(.scene(actionSet.uniqueIdentifier.uuidString))
            }
        }
        return automation
    }

    private func read(_ timer: HMTimerTrigger, into automation: inout HomeAutomation) {
        automation.isTimer = true
        let time = Calendar.current.dateComponents([.hour, .minute], from: timer.fireDate)
        automation.triggers = [.time(.init(hour: time.hour ?? 0, minute: time.minute ?? 0))]
        guard let recurrence = timer.recurrence else {
            automation.runsOnce = true
            return
        }
        if let weekday = recurrence.weekday {
            automation.weekdays = [weekday]
        } else if recurrence.weekOfYear == 1 || recurrence.day == 7 {
            automation.weekdays = [Calendar.current.component(.weekday, from: timer.fireDate)]
        } else if recurrence.day != 1 {
            automation.hasKeptRepeat = true // every other day, every hour, …
        }
    }

    private func read(_ event: HMEventTrigger, into automation: inout HomeAutomation) {
        automation.triggers = event.events.enumerated().map { trigger($1) ?? .kept($0) }
        automation.condition = Self.predicateReader.condition(from: event.predicate)
        automation.runsOnce = event.executeOnce

        let weekdays = Set(event.recurrences?.compactMap(\.weekday) ?? [])
        automation.weekdays = weekdays.count == 7 ? [] : weekdays.sorted()

        for end in event.endEvents {
            if let duration = end as? HMDurationEvent, automation.turnOffAfter == nil {
                automation.turnOffAfter = Int(duration.duration)
            } else {
                automation.hasKeptEnd = true
            }
        }

        switch event.triggerActivationState {
        case .disabledNoHomeHub: automation.problem = .noHomeHub
        case .disabledNoCompatibleHomeHub: automation.problem = .outdatedHomeHub
        case .disabledNoLocationServicesAuthorization: automation.problem = .noLocationAccess
        default: break
        }
    }

    private func trigger(_ event: HMEvent) -> HomeAutomation.Trigger? {
        if let calendar = event as? HMCalendarEvent {
            return HomeAutomation.ClockTime(calendar.fireDateComponents).map(HomeAutomation.Trigger.time)
        }
        if let sun = event as? HMSignificantTimeEvent {
            return Self.sun(sun).map { .sun($0.0, offset: $0.1) }
        }
        if let presence = event as? HMPresenceEvent {
            return movement(presence).map(HomeAutomation.Trigger.people)
        }
        if let range = event as? HMCharacteristicThresholdRangeEvent {
            return .device(
                characteristic: range.characteristic.uniqueIdentifier.uuidString,
                .within(min: range.thresholdRange.minValue?.doubleValue, max: range.thresholdRange.maxValue?.doubleValue)
            )
        }
        // A generic class: casting to it fails, its properties work
        guard String(describing: Swift.type(of: event)).contains("CharacteristicEvent"),
              let characteristic = event.value(forKey: "characteristic") as? HMCharacteristic else { return nil }
        let id = characteristic.uniqueIdentifier.uuidString
        guard let value = event.value(forKey: "triggerValue") else { return .device(characteristic: id, .any) }
        return (value as? NSNumber).map { .device(characteristic: id, .becomes($0.doubleValue)) }
    }

    private func movement(_ event: HMPresenceEvent) -> HomeAutomation.Movement? {
        switch (event.presenceEventType, event.presenceUserType) {
        case (.everyEntry, .homeUsers): return .anyoneArrives
        case (.everyExit, .homeUsers): return .anyoneLeaves
        case (.firstEntry, .homeUsers): return .firstArrives
        case (.lastExit, .homeUsers): return .lastLeaves
        case (.everyEntry, .currentUser), (.firstEntry, .currentUser): return .iArrive
        case (.everyExit, .currentUser), (.lastExit, .currentUser): return .iLeave
        default: return nil // only some of the people
        }
    }

    private func write(_ action: HMAction) -> HomeAutomation.Action? {
        guard String(describing: Swift.type(of: action)).contains("CharacteristicWriteAction"),
              let characteristic = action.value(forKey: "characteristic") as? HMCharacteristic,
              let value = action.value(forKey: "targetValue") as? NSNumber else { return nil }
        return .set(characteristic: characteristic.uniqueIdentifier.uuidString, value: value.doubleValue)
    }

    // MARK: - Conditions

    static let predicateReader = HomeAutomationPredicateReader(
        keyPaths: .init(
            characteristic: HMCharacteristicKeyPath,
            value: HMCharacteristicValueKeyPath,
            people: HMPresenceKeyPath,
            sunrise: HMSignificantEvent.sunrise.rawValue,
            sunset: HMSignificantEvent.sunset.rawValue
        ),
        constant: { value in
            if let characteristic = value as? HMCharacteristic {
                return .characteristic(characteristic.uniqueIdentifier.uuidString)
            }
            if let event = value as? HMSignificantTimeEvent {
                return sun(event).map { .sun($0.0, offset: $0.1) }
            }
            return (value as? HMPresenceEvent).flatMap(presence).map { .people($0) }
        }
    )

    private static func presence(_ event: HMPresenceEvent) -> HomeAutomation.Presence? {
        switch (event.presenceEventType, event.presenceUserType) {
        case (.atHome, .homeUsers): return .someoneHome
        case (.notAtHome, .homeUsers): return .nobodyHome
        case (.atHome, .currentUser): return .iAmHome
        case (.notAtHome, .currentUser): return .iAmAway
        default: return nil
        }
    }

    /// HomeKit splits an offset into hours and minutes.
    private static func sun(_ event: HMSignificantTimeEvent) -> (HomeAutomation.SunEvent, Int)? {
        let offset = (event.offset?.hour ?? 0) * 60 + (event.offset?.minute ?? 0)
        switch event.significantEvent {
        case .sunrise: return (.sunrise, offset)
        case .sunset: return (.sunset, offset)
        default: return nil
        }
    }

    // MARK: - Devices

    private func devices(_ accessory: HMAccessory) -> [HomeAutomationData.Device] {
        accessory.services.compactMap { service in
            guard service.serviceType != HMServiceTypeAccessoryInformation else { return nil }
            let characteristics = service.characteristics.compactMap(characteristic)
            guard !characteristics.isEmpty else { return nil }
            return .init(
                id: service.uniqueIdentifier.uuidString,
                name: service.name.isEmpty ? accessory.name : service.name,
                room: accessory.room?.name,
                type: service.shownType,
                characteristics: characteristics
            )
        }
    }

    /// Numbers and switches that can be watched or set.
    private func characteristic(_ characteristic: HMCharacteristic) -> HomeAutomationData.Characteristic? {
        let notifies = characteristic.properties.contains(HMCharacteristicPropertySupportsEventNotification)
        let isWritable = characteristic.properties.contains(HMCharacteristicPropertyWritable)
        guard notifies || isWritable, characteristic.isNumeric else { return nil }
        let metadata = characteristic.metadata
        return .init(
            id: characteristic.uniqueIdentifier.uuidString,
            type: characteristic.characteristicType,
            name: characteristic.localizedDescription,
            value: (characteristic.value as? NSNumber)?.doubleValue,
            min: metadata?.minimumValue?.doubleValue,
            max: metadata?.maximumValue?.doubleValue,
            step: metadata?.stepValue?.doubleValue,
            unit: metadata?.units,
            notifies: notifies,
            isWritable: isWritable
        )
    }
}

extension HMService {

    /// What it is to people. A switch or an outlet that the Home app was told
    /// to show as a light or a fan keeps that in associatedServiceType.
    var shownType: String {
        guard serviceType == HMServiceTypeSwitch || serviceType == HMServiceTypeOutlet else { return serviceType }
        return associatedServiceType ?? serviceType
    }
}

extension HMCharacteristic {

    var isNumeric: Bool {
        switch metadata?.format {
        case HMCharacteristicMetadataFormatString, HMCharacteristicMetadataFormatData,
             HMCharacteristicMetadataFormatTLV8, HMCharacteristicMetadataFormatArray,
             HMCharacteristicMetadataFormatDictionary:
            return false
        default:
            return true
        }
    }

    /// The number as the kind of value HomeKit expects.
    func number(_ value: Double) -> NSNumber {
        switch metadata?.format {
        case HMCharacteristicMetadataFormatBool: return NSNumber(value: value != 0)
        case HMCharacteristicMetadataFormatFloat: return NSNumber(value: value)
        default: return value == value.rounded() ? NSNumber(value: Int(value)) : NSNumber(value: value)
        }
    }
}
