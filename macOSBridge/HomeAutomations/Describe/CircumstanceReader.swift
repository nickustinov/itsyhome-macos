//
//  CircumstanceReader.swift
//  macOSBridge
//
//  Reads what happens or is so: "the front door opens", "nobody is home"
//

import Foundation

/// What a circumstance is as the start of an automation, and as a limit of it.
struct Circumstance {

    /// One of several devices it can be about.
    struct Choice {
        let label: String
        let trigger: HomeAutomation.Trigger
        let condition: HomeAutomation.Condition?
    }

    let piece: SentencePieces.Piece
    var trigger: HomeAutomation.Trigger?
    var condition: HomeAutomation.Condition?
    var choices: [Choice] = []
    /// Something that happens, such as a door opening.
    var isEvent = false
    /// "only if", "while", "unless"
    var isLimit = false
    var doubt: DescribedPart.Doubt?
}

struct CircumstanceReader {

    typealias Device = HomeAutomationData.Device

    let words: HomeAutomationWords
    let names: HomeNames
    let chooser: DescriberChooser

    /// Several when the words name several devices.
    func read(_ piece: SentencePieces.Piece, isLimit: Bool) async throws -> [Circumstance] {
        let sensing = names.data.devices.filter { !DeviceKind.isCameraPart($0) && !words.features(of: $0, for: .trigger).isEmpty }
        let found = names.devices(in: piece.words, among: sensing)
        let macSensors = sensing.filter { words.macSensor($0) != nil }
        let near = found.named + found.similar.filter { found.named.isEmpty || names.name(of: $0, contains: found.named) }

        var result = Circumstance(piece: piece, isLimit: isLimit)
        if found.isMissing {
            result.doubt = .missing
            return [result]
        }
        if let topic = HomeLexicon.impossible(in: piece.words, among: topics(found, near, macSensors)) {
            result.doubt = .impossible(topic)
            return [result]
        }

        // What the words say plainly, then the model
        if found.named.isEmpty, near.isEmpty || piece.matches(HomeLexicon.home), let people = PeopleLexicon.meaning(of: piece.words) {
            switch people.meaning {
            case .movement(let movement): (result.trigger, result.condition, result.isEvent) = (.people(movement), movement.after.map(HomeAutomation.Condition.people), true)
            case .presence(let presence): (result.trigger, result.condition) = (.people(presence.start), .people(presence))
            }
            result.doubt = people.isExact ? nil : .guess
            return [result]
        }
        var chosen = plain(piece, found, near)
        if chosen == nil {
            chosen = try await chooser.choose(piece.words, options(for: piece, found, near, macSensors))
        }
        if case .someDevice? = chosen?.meaning {
            chosen = try await chooser.choose(piece.words, options(sensing))
        }
        // Nothing about people was said, or about who is in one room: not even
        // worth a question
        let isRoom = !piece.matches(HomeLexicon.home) && names.isRoomOnly(names.said(in: piece.words))
        if chosen?.isAboutPeople == true, !piece.matches(HomeLexicon.people) || isRoom { chosen = nil }
        switch chosen?.meaning {
        case .movement(let chosen)?:
            let movement = exact(chosen, in: piece)
            (result.trigger, result.condition, result.isEvent) = (.people(movement), movement.after.map(HomeAutomation.Condition.people), true)
        case .presence(let presence)?:
            (result.trigger, result.condition) = (.people(presence.start), .people(presence))
        case .change(let device, let option)?, .state(let device, let option)?:
            if case .change? = chosen?.meaning { result.isEvent = true }
            let option = corrected(option, on: device, piece.words)
            let isBackedUp = near.contains(device) || words.macSensor(device) != nil && piece.matches(HomeLexicon.thisMac)
            // The model finds something in any list
            guard isBackedUp || words.macSensor(device) != nil else {
                result.doubt = .notUnderstood
                return [result]
            }
            func same(_ devices: [Device]) -> [(device: Device, option: DeviceOption)] {
                devices.compactMap { other in (other == device ? option : sameOption(option, on: other)).map { (other, $0) } }
            }
            // "the door or the window" is two, "the window" of three is one of
            // them. A lock and a sensor can share a name: only one opens
            let named = same(found.named.contains(device) ? found.named : [device])
            let equals = found.named.contains(device) ? named.filter { $0.device.name == device.name } : same(found.equals(of: device))
            if found.group == nil, equals.count > 1, !piece.matches(HomeLexicon.any), !isAnyLeak(piece, equals.map(\.device)) {
                result.doubt = .ambiguous
                result.choices = equals.map { device, option in
                    let numbers = numbers(in: piece.words, for: option, of: device)
                    return .init(label: names.fullLabel(device), trigger: trigger(option, numbers), condition: condition(option, numbers))
                }
                return [result]
            }
            let all = found.group == nil && equals.count > 1 ? equals : named
            let isElsewhere = names.isElsewhere(all.map(\.device), piece.words)
            return all.map { device, option in
                var result = result
                let numbers = numbers(in: piece.words, for: option, of: device)
                result.trigger = trigger(option, numbers)
                result.condition = condition(option, numbers)
                result.doubt = !isBackedUp || isElsewhere ? .guess : needsNumber(option) && numbers.isEmpty ? .numberMissing : nil
                return result
            }
        case .time?, .someDevice?, .nothing?, nil:
            result.doubt = .notUnderstood
        }
        return [result]
    }

    /// "When a leak is detected" is wherever there is one, and so is smoke.
    private func isAnyLeak(_ piece: SentencePieces.Piece, _ devices: [Device]) -> Bool {
        let types = [CharacteristicTypes.leakDetected, CharacteristicTypes.smokeDetected, CharacteristicTypes.carbonMonoxideDetected]
        return names.said(in: piece.words).names.isEmpty && devices.allSatisfy { device in device.characteristics.contains { types.contains($0.type) } }
    }

    /// "the front door opens": a device, and a word for what it does.
    private func plain(_ piece: SentencePieces.Piece, _ found: HomeNames.Devices, _ near: [Device]) -> CircumstanceOption? {
        if let button = near.first(where: isButton) {
            // A doorbell is a button that rings
            let press = HomeLexicon.impossible(in: piece.words, among: [.doorbell]) != nil ? 0 : HomeLexicon.presses.first { piece.matches($0.pattern) }?.value
            let option = CircumstanceOption.options(button, names: names, words: words).first { option in
                if case .change(_, let change) = option.meaning, case .state(let value) = change.kind { return value == press }
                return false
            }
            if let option { return option }
        }
        // Motion, smoke and water are there or not
        let detected = [CharacteristicTypes.motionDetected, CharacteristicTypes.smokeDetected, CharacteristicTypes.leakDetected]
        let kinds = HomeLexicon.kinds.first { piece.matches($0.pattern) }?.types ?? (piece.matches(HomeLexicon.sensor) ? detected : [])
        if !detected.filter(kinds.contains).isEmpty {
            let wanted: Double = piece.matches(HomeLexicon.stops) ? 0 : 1
            let option = options(near).first { option in
                guard case .change(_, let change) = option.meaning, let type = words.find(change.characteristic)?.characteristic.type else { return false }
                return kinds.contains(type) && change.kind == .state(wanted)
            }
            if let option { return option }
        }
        let hasNumber = !HomeNames.numbers(in: piece.words, of: found.named.first).isEmpty
        let said = hasNumber ? Set([HomeLexicon.polarity(of: piece.words, among: [.above, .below])].compactMap { $0 }) : HomeLexicon.states(in: piece.words)
        let isState = piece.matches(HomeLexicon.isSo)
        let fitting = (hasNumber ? measured(near, piece) : options(near)).compactMap { option -> (device: Device, option: CircumstanceOption)? in
            switch option.meaning {
            case .change(let device, let change) where !isState && polarity(change).map(said.contains) == true: return (device, option)
            case .state(let device, let state) where isState && polarity(state).map(said.contains) == true: return (device, option)
            default: return nil
            }
        }
        // Else the one that is most like the words
        return (fitting.first { found.named.contains($0.device) } ?? fitting.first)?.option
    }

    /// What this home can't know: a doorbell may be one of its buttons, and a
    /// call is this Mac's microphone.
    private func topics(_ found: HomeNames.Devices, _ near: [Device], _ macSensors: [Device]) -> [ImpossibleTopic] {
        let hasButton = near.contains(where: isButton)
        guard found.named.isEmpty else { return hasButton ? [] : [.doorbell] }
        let hasMicrophone = macSensors.contains { words.macSensor($0) == .microphone }
        return ImpossibleTopic.circumstances.filter { !($0 == .doorbell && hasButton) && !($0 == .phone && hasMicrophone) }
    }

    private func isButton(_ device: Device) -> Bool {
        device.characteristics.contains { $0.type == AutomationCharacteristicTypes.buttonPress }
    }

    /// The shorter the list, the better the model chooses.
    private func options(for piece: SentencePieces.Piece, _ found: HomeNames.Devices, _ near: [Device], _ macSensors: [Device]) -> [CircumstanceOption] {
        if !HomeNames.numbers(in: piece.words, of: found.named.first).isEmpty, HomeLexicon.polarity(of: piece.words, among: [.above, .below]) != nil {
            let measured = measured(near, piece)
            if !measured.isEmpty { return measured }
        }
        if !found.named.isEmpty { return options(near) }
        if !macSensors.isEmpty, near.allSatisfy(macSensors.contains), piece.matches(HomeLexicon.thisMac) { return options(near.isEmpty ? macSensors : near) }
        if near.isEmpty, piece.matches(HomeLexicon.home) { return CircumstanceOption.people }
        // "no one's moved on the landing" is not about who is home
        let isSensed = piece.matches(HomeLexicon.sensor) || HomeLexicon.kinds.contains { piece.matches($0.pattern) }
        if isSensed, !near.isEmpty { return CircumstanceOption.others + options(near) }
        let devices = near + macSensors.filter { !near.contains($0) }
        return CircumstanceOption.people + CircumstanceOption.others + options(devices) + (near.isEmpty ? [.someDevice] : [])
    }

    /// What has a number. "Over 26 in the bedroom" is a temperature, unless the
    /// words say per cent.
    private func measured(_ devices: [Device], _ piece: SentencePieces.Piece) -> [CircumstanceOption] {
        let all = options(devices).filter(\.isMeasured)
        let temperatures = all.filter { option in
            guard case .change(_, let device) = option.meaning else {
                if case .state(_, let device) = option.meaning { return words.find(device.characteristic)?.characteristic.type == CharacteristicTypes.currentTemperature }
                return false
            }
            return words.find(device.characteristic)?.characteristic.type == CharacteristicTypes.currentTemperature
        }
        return temperatures.isEmpty || piece.matches(HomeLexicon.perCent) ? all : temperatures
    }

    private func options(_ devices: [Device]) -> [CircumstanceOption] {
        devices.prefix(DescriberChooser.mostDevices).flatMap { CircumstanceOption.options($0, names: names, words: words) }
    }

    // MARK: - What the words say better than the model

    /// Anyone, the first or the last.
    private func exact(_ movement: HomeAutomation.Movement, in piece: SentencePieces.Piece) -> HomeAutomation.Movement {
        switch movement {
        case .anyoneLeaves where piece.matches(HomeLexicon.last), .iLeave where piece.matches(HomeLexicon.last): return .lastLeaves
        case .anyoneArrives where piece.matches(HomeLexicon.first): return .firstArrives
        default: return movement
        }
    }

    /// Opens and not closes, above and not below.
    private func corrected(_ option: DeviceOption, on device: Device, _ text: String) -> DeviceOption {
        guard let chosen = polarity(option), HomeLexicon.polarity(of: text, among: [chosen, chosen.opposite]) == chosen.opposite else { return option }
        return (words.triggerOptions(device) + words.conditionOptions(device)).flatMap(\.options).first {
            $0.characteristic == option.characteristic && polarity($0) == chosen.opposite && $0.kind.isSameSort(as: option.kind)
        } ?? option
    }

    private func polarity(_ option: DeviceOption) -> HomeLexicon.Polarity? {
        switch option.kind {
        case .compare(.above), .compare(.atLeast), .crosses(min: true, max: false): return .above
        case .compare(.below), .compare(.atMost), .crosses(min: false, max: true): return .below
        case .state(let value): return words.find(option.characteristic).flatMap { HomeLexicon.Polarity(type: $0.characteristic.type, value: value) }
        default: return nil
        }
    }

    /// The same thing on another device: "the door or the window opens".
    private func sameOption(_ option: DeviceOption, on device: Device) -> DeviceOption? {
        guard let type = words.find(option.characteristic)?.characteristic.type else { return nil }
        return (words.triggerOptions(device) + words.conditionOptions(device)).flatMap(\.options).first {
            $0.kind == option.kind && words.find($0.characteristic)?.characteristic.type == type
        }
    }

    // MARK: - As a trigger and as a condition

    private func needsNumber(_ option: DeviceOption) -> Bool {
        switch option.kind {
        case .compare, .crosses: return true
        case .state, .any: return false
        }
    }

    /// As HomeKit stores them.
    private func numbers(in text: String, for option: DeviceOption, of device: Device) -> [Double] {
        guard case .number(let unit)? = words.feature(option.characteristic)?.kind else { return [] }
        return HomeNames.numbers(in: text, of: device).map(unit.stored)
    }

    private func trigger(_ option: DeviceOption, _ numbers: [Double]) -> HomeAutomation.Trigger {
        guard case .compare(let comparison) = option.kind else { return words.trigger(option, numbers: numbers) }
        let isUp = comparison == .above || comparison == .atLeast
        return words.trigger(.init(characteristic: option.characteristic, kind: .crosses(min: isUp, max: !isUp), title: ""), numbers: numbers)
    }

    /// Nil for a button, which is never in a state.
    private func condition(_ option: DeviceOption, _ numbers: [Double]) -> HomeAutomation.Condition? {
        if words.find(option.characteristic)?.characteristic.type == AutomationCharacteristicTypes.buttonPress { return nil }
        guard case .crosses(let hasMin, let hasMax) = option.kind else { return words.condition(option, number: numbers.first) }
        func compare(_ comparison: HomeAutomation.Comparison, _ number: Double?) -> HomeAutomation.Condition {
            words.condition(.init(characteristic: option.characteristic, kind: .compare(comparison), title: ""), number: number)
        }
        if hasMin, hasMax, numbers.count > 1 {
            return .all([compare(.atLeast, numbers[0]), compare(.atMost, numbers[1])])
        }
        return compare(hasMin ? .above : .below, numbers.first)
    }
}

extension DeviceOption.Kind {
    /// Both a state, both a comparison, or both a crossing.
    fileprivate func isSameSort(as other: Self) -> Bool {
        switch (self, other) {
        case (.state, .state), (.compare, .compare), (.crosses, .crosses), (.any, .any): return true
        default: return false
        }
    }
}

extension HomeLexicon.Polarity {
    /// What a value of a characteristic means.
    init?(type: String, value: Double) {
        switch type {
        case CharacteristicTypes.powerState, CharacteristicTypes.active: self = value == 0 ? .off : .on
        case CharacteristicTypes.contactSensorState: self = value == 0 ? .closed : .open
        case CharacteristicTypes.currentDoorState, CharacteristicTypes.targetDoorState: self = value == 0 ? .open : .closed
        case CharacteristicTypes.lockCurrentState, CharacteristicTypes.lockTargetState: self = value == 0 ? .unlocked : .locked
        case CharacteristicTypes.targetPosition where value == 100: self = .open
        case CharacteristicTypes.targetPosition where value == 0: self = .closed
        case CharacteristicTypes.targetHeatingCoolingState where value == 0: self = .off
        case CharacteristicTypes.securitySystemTargetState where value == 3: self = .off
        default: return nil
        }
    }
}
