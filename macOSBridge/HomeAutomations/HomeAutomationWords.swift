//
//  HomeAutomationWords.swift
//  macOSBridge
//
//  Says the parts of an automation in words
//

import Foundation

struct HomeAutomationWords {

    typealias Device = HomeAutomationData.Device
    typealias Characteristic = HomeAutomationData.Characteristic

    private let devices: [String: (device: Device, characteristic: Characteristic)]
    private let scenes: [String: HomeAutomationData.Scene]
    /// The names Apple Home has for this Mac's own sensors.
    private let macSensorNames: [String: MacSensorKind]
    /// Names that devices in several rooms have.
    private let sharedNames: Set<String>

    init(data: HomeAutomationData, macName: String = MacDeviceIdentity.computerName) {
        devices = Dictionary(
            data.devices.flatMap { device in device.characteristics.map { ($0.id, (device, $0)) } },
            uniquingKeysWith: { first, _ in first }
        )
        scenes = Dictionary(data.scenes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        macSensorNames = Dictionary(
            MacSensorKind.allCases.map { ($0.homeKitAccessoryName(macName: macName), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        sharedNames = Set(Dictionary(grouping: data.devices, by: \.name).filter { Set($0.value.map(\.room)).count > 1 }.keys)
    }

    // MARK: - Devices

    /// With its room where another room has one of the same name.
    func name(of device: Device) -> String {
        guard sharedNames.contains(device.name), let room = device.room else { return device.name }
        return "\(device.name) (\(room))"
    }

    func scene(_ id: String) -> HomeAutomationData.Scene? {
        scenes[id]
    }

    func find(_ characteristic: String) -> (device: Device, characteristic: Characteristic)? {
        devices[characteristic]
    }

    func macSensor(_ device: Device) -> MacSensorKind? {
        device.type == ServiceTypes.occupancySensor ? macSensorNames[device.name] : nil
    }

    func feature(_ characteristic: String) -> DeviceFeature? {
        guard let found = devices[characteristic] else { return nil }
        return DeviceFeature.known(found.characteristic.type, isThisMac: macSensor(found.device) != nil)
            ?? DeviceFeature(name: found.characteristic.name, kind: .number(.plain), uses: .sensing)
    }

    /// "Hall light", or "Hall thermostat – humidity" when the device has more
    /// than one thing to say.
    func name(_ characteristic: String) -> String {
        guard let found = devices[characteristic] else { return Self.missingDevice }
        guard let feature = feature(characteristic)?.name, !found.device.name.localizedCaseInsensitiveContains(feature) else {
            return name(of: found.device)
        }
        return "\(name(of: found.device)) – \(Self.nameInSentence(feature))"
    }

    func isMissing(_ characteristic: String) -> Bool {
        devices[characteristic] == nil
    }

    func value(_ value: Double, of characteristic: String) -> String {
        guard let feature = feature(characteristic) else { return "\(value)" }
        switch feature.kind {
        case .states: return feature.state(value)?.word ?? value.formatted()
        case .number(let unit): return unit.text(value)
        case .color: return feature.name ?? ""
        }
    }

    // MARK: - Parts

    func text(_ trigger: HomeAutomation.Trigger) -> String {
        switch trigger {
        case .time(let time):
            return String(localized: "home_automations.at", defaultValue: "At \(Self.text(time))", bundle: .macOSBridge)
        case .sun(let event, let offset):
            guard offset == 0 else { return Self.text(event, offset: offset) }
            // Whole sentences: many languages say "at sunset" unlike "at 8:00", and join the words ("au coucher du soleil")
            switch event {
            case .sunrise: return String(localized: "home_automations.at_sunrise", defaultValue: "At sunrise", bundle: .macOSBridge)
            case .sunset: return String(localized: "home_automations.at_sunset", defaultValue: "At sunset", bundle: .macOSBridge)
            }
        case .people(let movement):
            return Self.text(movement)
        case .device(let characteristic, let change):
            return "\(name(characteristic)) \(Self.inSentence(text(change, of: characteristic)))"
        case .kept:
            return Self.keptTrigger
        }
    }

    func text(_ change: HomeAutomation.Change, of characteristic: String) -> String {
        switch change {
        case .any:
            return String(localized: "home_automations.change.any", defaultValue: "Changes", bundle: .macOSBridge)
        case .becomes(let value):
            if let state = feature(characteristic)?.state(value) { return state.change }
            return String(localized: "home_automations.change.changes_to", defaultValue: "Changes to \(self.value(value, of: characteristic))", bundle: .macOSBridge)
        case .within(let min?, nil):
            return String(localized: "home_automations.change.rises_above", defaultValue: "Rises above \(value(min, of: characteristic))", bundle: .macOSBridge)
        case .within(nil, let max?):
            return String(localized: "home_automations.change.drops_below", defaultValue: "Drops below \(value(max, of: characteristic))", bundle: .macOSBridge)
        case .within(let min, let max):
            return String(localized: "home_automations.change.gets_between", defaultValue: "Gets between \(value(min ?? 0, of: characteristic)) and \(value(max ?? 0, of: characteristic))", bundle: .macOSBridge)
        }
    }

    /// As it reads inside a sentence; a device keeps its name as it is.
    func text(_ condition: HomeAutomation.Condition) -> String {
        switch condition {
        case .all(let parts):
            return parts.map { part -> String in
                if case .any = part { return "(\(text(part)))" }
                return text(part)
            }.joined(separator: Self.and)
        case .any(let parts):
            return parts.map(text).joined(separator: Self.or)
        case .time(let after, let before):
            return Self.inSentence(Self.text(after: after, before: before))
        case .people(let presence):
            return Self.inSentence(Self.text(presence))
        case .device(let characteristic, let comparison, let value):
            return "\(name(characteristic)) \(Self.inSentence(text(comparison, value, of: characteristic)))"
        case .kept:
            return Self.inSentence(Self.keptCondition)
        }
    }

    func text(_ comparison: HomeAutomation.Comparison, _ value: Double, of characteristic: String) -> String {
        if comparison == .equal, let state = feature(characteristic)?.state(value) { return state.condition }
        let word = self.value(value, of: characteristic)
        switch comparison {
        case .equal: return String(localized: "home_automations.state.is", defaultValue: "Is \(word)", bundle: .macOSBridge)
        case .notEqual: return String(localized: "home_automations.state.is_not", defaultValue: "Is not \(word)", bundle: .macOSBridge)
        case .above: return String(localized: "home_automations.state.above", defaultValue: "Is above \(word)", bundle: .macOSBridge)
        case .atLeast: return String(localized: "home_automations.state.at_least", defaultValue: "Is at least \(word)", bundle: .macOSBridge)
        case .below: return String(localized: "home_automations.state.below", defaultValue: "Is below \(word)", bundle: .macOSBridge)
        case .atMost: return String(localized: "home_automations.state.at_most", defaultValue: "Is at most \(word)", bundle: .macOSBridge)
        }
    }

    /// One entry per scene and device: "Evening", "Hall light on, 60%".
    func texts(_ actions: [HomeAutomation.Action]) -> [String] {
        var order: [String] = []
        var values: [String: [String]] = [:]
        for action in actions {
            switch action {
            case .scene(let id):
                order.append(scenes[id]?.name ?? Self.missingScene)
            case .set(let characteristic, let value):
                let name = (devices[characteristic]?.device).map(name) ?? Self.missingDevice
                if values[name] == nil { order.append(name) }
                values[name, default: []] += [setting(characteristic, value)].compactMap { $0 }
            }
        }
        return order.map { name in
            guard let said = values[name], !said.isEmpty else { return name }
            return "\(name) \(said.joined(separator: Self.listSeparator))"
        }
    }

    /// Nil for what Itsyhome has no word for: "0" alone says nothing.
    private func setting(_ characteristic: String, _ value: Double) -> String? {
        guard let type = devices[characteristic]?.characteristic.type, let feature = DeviceFeature.known(type) else { return nil }
        // Saturation goes without saying: its hue already said "colour"
        if type == CharacteristicTypes.saturation { return nil }
        if case .states = feature.kind, feature.state(value) == nil { return nil }
        let word = self.value(value, of: characteristic)
        // A colour is said by the feature's name
        if case .color = feature.kind { return Self.nameInSentence(word) }
        return Self.inSentence(word)
    }

    // MARK: - The whole

    /// "Front door opens or Hall motion detects motion"
    func triggers(_ automation: HomeAutomation) -> String {
        automation.triggers.enumerated().map { index, trigger -> String in
            if case .device = trigger { return text(trigger) }
            return index == 0 ? text(trigger) : Self.inSentence(text(trigger))
        }.joined(separator: Self.or)
    }

    /// "Weekdays", "Only if nobody is home"
    func limits(_ automation: HomeAutomation) -> [String] {
        var limits = automation.weekdays.isEmpty ? [] : [Self.text(weekdays: automation.weekdays)]
        if let condition = automation.condition {
            limits.append(String(localized: "home_automations.only_if", defaultValue: "Only if \(text(condition))", bundle: .macOSBridge))
        }
        return limits
    }

    func actions(_ automation: HomeAutomation) -> String {
        var parts = texts(automation.actions).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        if automation.keptActionCount > 0 { parts.append(Self.keptAction) }
        if let seconds = automation.turnOffAfter { parts.append(Self.text(turnOffAfter: seconds)) }
        return parts.joined(separator: Self.phraseSeparator)
    }

    // MARK: - Times

    static func text(_ time: HomeAutomation.ClockTime) -> String {
        let date = Calendar.current.date(from: time.components) ?? .distantPast
        return date.formatted(date: .omitted, time: .shortened)
    }

    /// "sunset", "30 min before sunset". Whole sentences, as many languages
    /// word "before sunrise" unlike "before sunset" ("prima dell'alba", "prima del tramonto").
    static func text(_ event: HomeAutomation.SunEvent, offset: Int) -> String {
        let length = duration(abs(offset) * 60)
        switch (event, offset) {
        case (.sunrise, 0): return String(localized: "home_automations.sunrise", defaultValue: "sunrise", bundle: .macOSBridge)
        case (.sunset, 0): return String(localized: "home_automations.sunset", defaultValue: "sunset", bundle: .macOSBridge)
        case (.sunrise, ..<0): return String(localized: "home_automations.length_before_sunrise", defaultValue: "\(length) before sunrise", bundle: .macOSBridge)
        case (.sunrise, _): return String(localized: "home_automations.length_after_sunrise", defaultValue: "\(length) after sunrise", bundle: .macOSBridge)
        case (.sunset, ..<0): return String(localized: "home_automations.length_before_sunset", defaultValue: "\(length) before sunset", bundle: .macOSBridge)
        case (.sunset, _): return String(localized: "home_automations.length_after_sunset", defaultValue: "\(length) after sunset", bundle: .macOSBridge)
        }
    }

    static func text(_ moment: HomeAutomation.Moment) -> String {
        switch moment {
        case .clock(let time): return text(time)
        case .sun(let event, let offset): return text(event, offset: offset)
        }
    }

    static func text(after: HomeAutomation.Moment?, before: HomeAutomation.Moment?) -> String {
        switch (after, before) {
        case (let after?, let before?):
            return String(localized: "home_automations.between", defaultValue: "Between \(text(after)) and \(text(before))", bundle: .macOSBridge)
        case (let after?, nil):
            return String(localized: "home_automations.after", defaultValue: "After \(text(after))", bundle: .macOSBridge)
        case (nil, let before?):
            return String(localized: "home_automations.before", defaultValue: "Before \(text(before))", bundle: .macOSBridge)
        case (nil, nil):
            return String(localized: "home_automations.any_time", defaultValue: "Any time", bundle: .macOSBridge)
        }
    }

    static func duration(_ seconds: Int) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .short
        formatter.allowedUnits = [.day, .hour, .minute, .second]
        return formatter.string(from: TimeInterval(seconds)) ?? ""
    }

    static func text(turnOffAfter seconds: Int) -> String {
        String(localized: "home_automations.off_after", defaultValue: "off after \(duration(seconds))", bundle: .macOSBridge)
    }

    /// "Mon, Wed, Fri", in the order of the user's week.
    static func text(weekdays: [Int], calendar: Calendar = .current) -> String {
        if Set(weekdays) == [2, 3, 4, 5, 6] {
            return String(localized: "home_automations.weekdays", defaultValue: "Weekdays", bundle: .macOSBridge)
        }
        if Set(weekdays) == [1, 7] {
            return String(localized: "home_automations.weekend", defaultValue: "Weekends", bundle: .macOSBridge)
        }
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        return order.filter(weekdays.contains).map { calendar.shortStandaloneWeekdaySymbols[$0 - 1] }.joined(separator: listSeparator)
    }

    // MARK: - People

    static func text(_ movement: HomeAutomation.Movement) -> String {
        switch movement {
        case .firstArrives: return String(localized: "home_automations.people.first_arrives", defaultValue: "The first person arrives", bundle: .macOSBridge)
        case .lastLeaves: return String(localized: "home_automations.people.last_leaves", defaultValue: "The last person leaves", bundle: .macOSBridge)
        case .anyoneArrives: return String(localized: "home_automations.people.anyone_arrives", defaultValue: "Anyone arrives", bundle: .macOSBridge)
        case .anyoneLeaves: return String(localized: "home_automations.people.anyone_leaves", defaultValue: "Anyone leaves", bundle: .macOSBridge)
        case .iArrive: return String(localized: "home_automations.people.i_arrive", defaultValue: "I arrive", bundle: .macOSBridge)
        case .iLeave: return String(localized: "home_automations.people.i_leave", defaultValue: "I leave", bundle: .macOSBridge)
        }
    }

    static func text(_ presence: HomeAutomation.Presence) -> String {
        switch presence {
        case .someoneHome: return String(localized: "home_automations.people.someone_home", defaultValue: "Someone is home", bundle: .macOSBridge)
        case .nobodyHome: return String(localized: "home_automations.people.nobody_home", defaultValue: "Nobody is home", bundle: .macOSBridge)
        case .iAmHome: return String(localized: "home_automations.people.i_am_home", defaultValue: "I'm home", bundle: .macOSBridge)
        case .iAmAway: return String(localized: "home_automations.people.i_am_away", defaultValue: "I'm away", bundle: .macOSBridge)
        }
    }

    // MARK: - Helpers

    static let and = String(localized: "home_automations.and", defaultValue: " and ", bundle: .macOSBridge)
    static let or = String(localized: "home_automations.or", defaultValue: " or ", bundle: .macOSBridge)
    /// Between short items: "Hall light on, 60%", "Mon, Wed". Chinese and Japanese list with "、"
    static let listSeparator = String(localized: "home_automations.list_separator", defaultValue: ", ", bundle: .macOSBridge)
    /// Between whole phrases: "Hall light on, 60%, Fan off". Chinese uses "，" here and "、" inside them.
    static let phraseSeparator = String(localized: "home_automations.phrase_separator", defaultValue: ", ", bundle: .macOSBridge)
    static let missingDevice = String(localized: "home_automations.missing_device", defaultValue: "Missing device", bundle: .macOSBridge)
    static let missingScene = String(localized: "home_automations.missing_scene", defaultValue: "Missing scene", bundle: .macOSBridge)
    static let keptTrigger = String(localized: "home_automations.kept.trigger", defaultValue: "A trigger from another app", bundle: .macOSBridge)
    static let keptCondition = String(localized: "home_automations.kept.condition", defaultValue: "A condition from another app", bundle: .macOSBridge)
    static let keptAction = String(localized: "home_automations.kept.action", defaultValue: "An action from another app", bundle: .macOSBridge)

    /// "Opens" after a device's name is "opens", and "A condition…" and
    /// "S’allume" are "a condition…" and "s’allume"; "CO₂" and "I'm" stay.
    static func inSentence(_ text: String) -> String {
        guard let first = text.first, first.isUppercase, let next = text.dropFirst().first else { return text }
        let isWord = next.isLowercase || (" ’'".contains(next) && first != "I")
        return isWord ? first.lowercased() + text.dropFirst() : text
    }

    /// A feature's name inside a sentence: "Hall thermostat – humidity".
    /// German keeps the capital, as it does for every noun.
    static func nameInSentence(_ name: String, language: String? = Bundle.macOSBridge.preferredLocalizations.first) -> String {
        language == "de" ? name : inSentence(name)
    }
}
