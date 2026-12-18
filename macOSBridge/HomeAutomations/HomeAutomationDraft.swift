//
//  HomeAutomationDraft.swift
//  macOSBridge
//
//  An automation while it's being edited
//

import Foundation

struct HomeAutomationDraft {

    typealias Condition = HomeAutomation.Condition
    typealias Device = HomeAutomationData.Device
    typealias Characteristic = HomeAutomationData.Characteristic

    /// Whether all conditions must be true, or any one is enough.
    enum Match {
        case all, any
    }

    /// Where a condition is: its row, and its place in the row's group.
    struct Place: Equatable {
        var row: Int
        var part: Int?
    }

    /// What still has to be done before it can be saved.
    enum Missing: Equatable {
        case trigger, action, device
    }

    let data: HomeAutomationData
    let words: HomeAutomationWords
    /// Nil for a new automation.
    let original: HomeAutomation?
    /// The automation this one is a copy of.
    let source: HomeAutomation?

    private(set) var automation: HomeAutomation
    private(set) var match = Match.all
    private(set) var conditions: [Condition] = []

    init(_ automation: HomeAutomation? = nil, isCopy: Bool = false, data: HomeAutomationData, words: HomeAutomationWords) {
        self.data = data
        self.words = words
        original = isCopy ? nil : automation
        source = isCopy ? automation : nil
        self.automation = automation ?? HomeAutomation()
        if isCopy {
            self.automation.id = ""
            self.automation.problem = nil
            self.automation.isTimer = false
        }
        switch automation?.condition {
        case .all(let parts)?: conditions = parts
        case .any(let parts)?: (match, conditions) = (.any, parts)
        case let single?: conditions = [single]
        case nil: break
        }
    }

    // MARK: - Result

    /// With a name made from its triggers if the user gave none.
    var edited: HomeAutomation {
        var edited = automation
        edited.name = automation.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if edited.name.isEmpty { edited.name = suggestedName }
        edited.condition = condition
        return edited
    }

    var change: HomeAutomationChange {
        var change = HomeAutomationChange(original, edited)
        change.source = source?.id
        return change
    }

    /// Whether saving it makes a scene. HomeKit lets apps set devices only
    /// through one, and an automation keeps the one it has.
    var makesScene: Bool {
        func setsDevices(_ automation: HomeAutomation) -> Bool {
            automation.keptActionCount > 0 || automation.actions.contains { $0.characteristic != nil }
        }
        guard setsDevices(automation) else { return false }
        guard let original, setsDevices(original) else { return true }
        return HomeAutomationSaver.needsReplacing(original, with: edited)
    }

    var condition: Condition? {
        switch conditions.count {
        case 0: return nil
        case 1: return conditions[0]
        default: return match == .all ? .all(conditions) : .any(conditions)
        }
    }

    var isEmpty: Bool {
        automation.triggers.isEmpty && automation.actions.isEmpty && automation.keptActionCount == 0 && conditions.isEmpty
    }

    var hasChanges: Bool {
        edited != original
    }

    var missing: Missing? {
        if automation.triggers.isEmpty { return .trigger }
        if automation.actions.isEmpty && automation.keptActionCount == 0 { return .action }
        if HomeAutomationIssue.characteristics(of: edited).contains(where: words.isMissing) { return .device }
        return nil
    }

    /// HomeKit takes letters, digits, spaces and apostrophes.
    var suggestedName: String {
        let name = (automation.triggers.first.map(words.text) ?? "").homeKitName
        return name.isEmpty ? String(localized: "home_automations.new_name", defaultValue: "New automation", bundle: .macOSBridge) : name
    }

    // MARK: - General

    mutating func setName(_ name: String) { automation.name = name }
    mutating func setTurnOffAfter(_ seconds: Int?) { automation.turnOffAfter = seconds }

    mutating func setRepeat(weekdays: [Int], once: Bool) {
        automation.weekdays = weekdays.count == 7 ? [] : weekdays.sorted()
        automation.runsOnce = once
    }

    // MARK: - Triggers

    mutating func addTrigger(_ trigger: HomeAutomation.Trigger) { automation.triggers.append(trigger) }
    mutating func setTrigger(_ trigger: HomeAutomation.Trigger, at index: Int) { automation.triggers[index] = trigger }
    mutating func removeTrigger(at index: Int) { automation.triggers.remove(at: index) }

    // MARK: - Conditions

    func condition(at place: Place) -> Condition {
        let row = conditions[place.row]
        guard let part = place.part else { return row }
        return Self.parts(row)?[part] ?? row
    }

    /// The conditions of a row that is a group.
    static func parts(_ condition: Condition) -> [Condition]? {
        switch condition {
        case .all(let parts), .any(let parts): return parts
        default: return nil
        }
    }

    mutating func addCondition(_ condition: Condition) { conditions.append(condition) }

    mutating func setCondition(_ condition: Condition, at place: Place) {
        guard let part = place.part, var parts = Self.parts(conditions[place.row]) else {
            conditions[place.row] = condition
            return
        }
        parts[part] = condition
        conditions[place.row] = group(parts)
    }

    /// "Or …" next to a condition that must be true, "and …" next to one of
    /// several that may be.
    mutating func addAlternative(_ condition: Condition, to row: Int) {
        conditions[row] = group((Self.parts(conditions[row]) ?? [conditions[row]]) + [condition])
    }

    mutating func removeCondition(at place: Place) {
        guard let part = place.part, var parts = Self.parts(conditions[place.row]) else {
            conditions.remove(at: place.row)
            return
        }
        parts.remove(at: part)
        conditions[place.row] = parts.count == 1 ? parts[0] : group(parts)
    }

    /// A group inside is always of the other kind: "a and (b or c)".
    private func group(_ parts: [Condition]) -> Condition {
        match == .all ? .any(parts) : .all(parts)
    }

    mutating func setMatch(_ match: Match) {
        self.match = match
        conditions = conditions.flatMap { row -> [Condition] in
            switch (row, match) {
            case (.all(let parts), .all), (.any(let parts), .any): return parts // says the same now
            default: return [row]
            }
        }
    }

    // MARK: - Actions

    enum ActionRow: Equatable {
        case scene(id: String)
        /// A device and what is set on it.
        case device(id: String, settings: [Setting])
    }

    struct Setting: Equatable {
        let characteristic: String
        let value: Double
    }

    var actionRows: [ActionRow] {
        var rows: [ActionRow] = []
        for action in automation.actions {
            switch action {
            case .scene(let id):
                rows.append(.scene(id: id))
            case .set(let characteristic, let value):
                let device = words.find(characteristic)?.device.id ?? characteristic
                let setting = Setting(characteristic: characteristic, value: value)
                if let index = rows.firstIndex(where: { if case .device(device, _) = $0 { return true } else { return false } }),
                   case .device(_, let settings) = rows[index] {
                    rows[index] = .device(id: device, settings: settings + [setting])
                } else {
                    rows.append(.device(id: device, settings: [setting]))
                }
            }
        }
        return rows
    }

    mutating func addScene(_ id: String) {
        if !automation.actions.contains(.scene(id)) { automation.actions.append(.scene(id)) }
    }

    mutating func replaceScene(_ id: String, with newId: String) {
        automation.actions = automation.actions.map { $0 == .scene(id) ? .scene(newId) : $0 }
    }

    /// Switched on, opened or unlocked is what people mostly want.
    mutating func addDevice(_ device: Device) {
        guard let (characteristic, feature) = words.features(of: device, for: .action).first else { return }
        set(characteristic.id, to: Self.firstValue(characteristic, feature))
    }

    mutating func set(_ characteristic: String, to value: Double) {
        if let index = automation.actions.firstIndex(where: { $0.characteristic == characteristic }) {
            automation.actions[index] = .set(characteristic: characteristic, value: value)
        } else {
            // Next to the device's other settings
            let device = words.find(characteristic)?.device.id
            let last = automation.actions.lastIndex { $0.characteristic.flatMap(words.find)?.device.id == device && device != nil }
            automation.actions.insert(.set(characteristic: characteristic, value: value), at: last.map { $0 + 1 } ?? automation.actions.endIndex)
        }
        keepPowerInStep(with: characteristic, value)
    }

    /// Off leaves nothing else to set, and a brightness means on.
    private mutating func keepPowerInStep(with characteristic: String, _ value: Double) {
        guard let device = words.find(characteristic)?.device,
              let power = device.characteristics.first(where: { [CharacteristicTypes.powerState, CharacteristicTypes.active].contains($0.type) }) else { return }
        if characteristic != power.id {
            automation.actions = automation.actions.map { $0 == .set(characteristic: power.id, value: 0) ? .set(characteristic: power.id, value: 1) : $0 }
        } else if value == 0 {
            unset(device.characteristics.map(\.id).filter { $0 != power.id })
        }
    }

    /// Leaves it as it is.
    mutating func unset(_ characteristics: [String]) {
        automation.actions.removeAll { $0.characteristic.map(characteristics.contains) ?? false }
    }

    mutating func remove(_ row: ActionRow) {
        switch row {
        case .scene(let id): automation.actions.removeAll { $0 == .scene(id) }
        case .device(_, let settings): unset(settings.map(\.characteristic))
        }
    }

    static func firstValue(_ characteristic: Characteristic, _ feature: DeviceFeature) -> Double {
        switch feature.kind {
        case .states(let states):
            return states[0].value
        case .number(let unit):
            if let value = characteristic.value, value > 0 { return value }
            return unit == .percent ? 100 : characteristic.max ?? 0
        case .color:
            return characteristic.value ?? 0
        }
    }
}

extension HomeAutomation.Action {
    var characteristic: String? {
        if case .set(let id, _) = self { return id }
        return nil
    }
}

extension String {
    /// Without what HomeKit refuses in a name.
    var homeKitName: String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " '’"))
        let words = String(String.UnicodeScalarView(unicodeScalars.map { allowed.contains($0) ? $0 : " " })).split(separator: " ")
        return words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "'’ "))
    }
}

// MARK: - What a device offers

extension HomeAutomationWords {

    /// What can be watched, required or set on a device, states first.
    func features(of device: Device, for use: DeviceFeature.Uses) -> [(characteristic: Characteristic, feature: DeviceFeature)] {
        let isThisMac = macSensor(device) != nil
        let usable = device.characteristics.filter { use == .action ? $0.isWritable : $0.notifies }
        let known = usable.compactMap { characteristic in
            DeviceFeature.known(characteristic.type, isThisMac: isThisMac)
                .flatMap { $0.uses.contains(use) ? (characteristic, $0) : nil }
        }
        return known.filter { !$0.1.states.isEmpty } + known.filter { $0.1.states.isEmpty }
    }
}

/// One way for a device to start an automation or to be required by one, as in
/// a menu: "Opens", "Humidity rises above".
struct DeviceOption: Equatable {

    enum Kind: Equatable {
        case state(Double)
        case compare(HomeAutomation.Comparison)
        /// Rises above, drops below, gets between: whether each edge is set.
        case crosses(min: Bool, max: Bool)
        case any
    }

    let characteristic: String
    let kind: Kind
    let title: String
}

extension HomeAutomationWords {

    /// By feature; the name is nil when the device has only one.
    typealias OptionGroup = (name: String?, options: [DeviceOption])

    func triggerOptions(_ device: Device) -> [OptionGroup] {
        groups(features(of: device, for: .trigger)) { characteristic, feature in
            feature.states.map { .init(characteristic: characteristic.id, kind: .state($0.value), title: $0.change) }
                + (feature.states.isEmpty ? [
                    .init(characteristic: characteristic.id, kind: .crosses(min: true, max: false), title: Self.risesAbove),
                    .init(characteristic: characteristic.id, kind: .crosses(min: false, max: true), title: Self.dropsBelow),
                    .init(characteristic: characteristic.id, kind: .crosses(min: true, max: true), title: Self.getsBetween)
                ] : [])
                + [.init(characteristic: characteristic.id, kind: .any, title: text(HomeAutomation.Change.any, of: characteristic.id))]
        }
    }

    func conditionOptions(_ device: Device) -> [OptionGroup] {
        groups(features(of: device, for: .condition)) { characteristic, feature in
            feature.states.map { .init(characteristic: characteristic.id, kind: .state($0.value), title: $0.condition) }
                + (feature.states.isEmpty ? [.above, .below, .atLeast, .atMost, .equal, .notEqual].map {
                    .init(characteristic: characteristic.id, kind: .compare($0), title: Self.title($0))
                } : [])
        }
    }

    private func groups(
        _ features: [(characteristic: Characteristic, feature: DeviceFeature)],
        options: (Characteristic, DeviceFeature) -> [DeviceOption]
    ) -> [OptionGroup] {
        features.map { (features.count > 1 ? $0.feature.name : nil, options($0.characteristic, $0.feature)) }
    }

    /// The first option, with the current reading as the number to start from.
    func firstTrigger(_ device: Device) -> HomeAutomation.Trigger? {
        triggerOptions(device).first?.options.first.map { trigger($0, numbers: []) }
    }

    func firstCondition(_ device: Device) -> HomeAutomation.Condition? {
        conditionOptions(device).first?.options.first.map { condition($0, number: nil) }
    }

    /// - Parameter numbers: the ones to keep when the option changes.
    func trigger(_ option: DeviceOption, numbers: [Double]) -> HomeAutomation.Trigger {
        let reading = find(option.characteristic)?.characteristic.value?.rounded() ?? 0
        let change: HomeAutomation.Change
        switch option.kind {
        case .state(let value): change = .becomes(value)
        case .any: change = .any
        case .compare: change = .becomes(numbers.first ?? reading)
        case .crosses(let hasMin, let hasMax):
            let low = numbers.first ?? reading
            let high = numbers.count > 1 ? numbers[1] : hasMin ? low + 5 : low
            change = .within(min: hasMin ? low : nil, max: hasMax ? high : nil)
        }
        return .device(characteristic: option.characteristic, change)
    }

    func condition(_ option: DeviceOption, number: Double?) -> HomeAutomation.Condition {
        let reading = find(option.characteristic)?.characteristic.value?.rounded() ?? 0
        switch option.kind {
        case .state(let value): return .device(characteristic: option.characteristic, .equal, value)
        case .compare(let comparison): return .device(characteristic: option.characteristic, comparison, number ?? reading)
        case .crosses, .any: return .device(characteristic: option.characteristic, .equal, number ?? reading)
        }
    }

    /// What a menu should show as chosen.
    func kind(of change: HomeAutomation.Change, characteristic: String) -> DeviceOption.Kind {
        switch change {
        case .any: return .any
        case .becomes(let value): return feature(characteristic)?.state(value) != nil ? .state(value) : .compare(.equal)
        case .within(let min, let max): return .crosses(min: min != nil, max: max != nil)
        }
    }

    func kind(of comparison: HomeAutomation.Comparison, _ value: Double, characteristic: String) -> DeviceOption.Kind {
        comparison == .equal && feature(characteristic)?.state(value) != nil ? .state(value) : .compare(comparison)
    }

    // MARK: - Titles

    private static let risesAbove = String(localized: "home_automations.option.rises_above", defaultValue: "Rises above", bundle: .macOSBridge)
    private static let dropsBelow = String(localized: "home_automations.option.drops_below", defaultValue: "Drops below", bundle: .macOSBridge)
    private static let getsBetween = String(localized: "home_automations.option.gets_between", defaultValue: "Gets between", bundle: .macOSBridge)

    static func title(_ comparison: HomeAutomation.Comparison) -> String {
        switch comparison {
        case .equal: return String(localized: "home_automations.option.equal", defaultValue: "Is exactly", bundle: .macOSBridge)
        case .notEqual: return String(localized: "home_automations.option.not_equal", defaultValue: "Is not", bundle: .macOSBridge)
        case .above: return String(localized: "home_automations.option.above", defaultValue: "Is above", bundle: .macOSBridge)
        case .atLeast: return String(localized: "home_automations.option.at_least", defaultValue: "Is at least", bundle: .macOSBridge)
        case .below: return String(localized: "home_automations.option.below", defaultValue: "Is below", bundle: .macOSBridge)
        case .atMost: return String(localized: "home_automations.option.at_most", defaultValue: "Is at most", bundle: .macOSBridge)
        }
    }
}
