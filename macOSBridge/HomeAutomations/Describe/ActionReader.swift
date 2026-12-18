//
//  ActionReader.swift
//  macOSBridge
//
//  Reads what to do: "turn the office light red", "everything off"
//

import Foundation

struct ActionReader {

    typealias Device = HomeAutomationData.Device
    typealias Action = HomeAutomation.Action

    let words: HomeAutomationWords
    let names: HomeNames
    let chooser: DescriberChooser

    /// - Parameters:
    ///   - previous: the characteristics of what "it" may be.
    ///   - used: the ones that the sentence did something with already.
    ///   - hasLength: whether the sentence says after how long.
    /// - Returns: nil for "turn it off again", which only goes with a length.
    func read(_ piece: SentencePieces.Piece, previous: [String], used: [String], hasLength: Bool) async throws -> DescribedPart? {
        var part = DescribedPart(words: piece.words, places: piece.places, section: .actions)
        if let scene = names.scene(in: piece.words) {
            part.content = .actions([.scene(scene.id)])
            return part
        }
        var last = previous.compactMap { words.find($0)?.device }.reduce(into: [Device]()) { if !$0.contains($1) { $0.append($1) } }
        last.removeAll { words.features(of: $0, for: .action).isEmpty }

        let (said, without) = piece.split(at: HomeLexicon.except)
        var devices: [Device] = []
        switch try await target(said, last, hasPrevious: !previous.isEmpty) {
        case .devices(let found, let doubt): (devices, part.doubt) = (found, doubt)
        case .oneOf(let equals):
            let (_, _, command) = try await actions(said, equals, hasLength: hasLength)
            part.doubt = .ambiguous
            part.choices = equals.map { .init(label: names.fullLabel($0), contents: [.actions(command($0))]) }
            return part
        case .scene(let id): (part.content, part.doubt) = (.actions([.scene(id)]), .guess)
        case .same:
            if hasLength, HomeLexicon.polarity(of: said, among: [.on, .off]) == .off { return nil }
            devices = last
            if devices.isEmpty { part.doubt = .notUnderstood }
        case .nothing(let doubt): part.doubt = doubt
        }
        if let without {
            switch names.find(without, among: devices, isAble: { _ in true }) {
            case .devices(let excluded, isSure: true): devices.removeAll(where: excluded.contains)
            // Better too many that can be seen than one too few that can't
            default: part.doubt = part.doubt ?? .guess
            }
        }
        if !HomeLexicon.rest.isMissing(in: said) {
            devices.removeAll { device in device.characteristics.contains { used.contains($0.id) } }
        }
        guard !devices.isEmpty else { return part }

        let (actions, doubt, _) = try await actions(said, devices, hasLength: hasLength)
        part.content = actions.isEmpty ? nil : .actions(actions)
        part.doubt = actions.isEmpty ? .notUnderstood : part.doubt ?? doubt
        return part
    }

    // MARK: - With what

    private enum Target {
        case devices([Device], DescribedPart.Doubt?)
        /// They fit equally well, so the user has to say.
        case oneOf([Device])
        case scene(String)
        case same
        case nothing(DescribedPart.Doubt)
    }

    private func target(_ text: String, _ last: [Device], hasPrevious: Bool) async throws -> Target {
        let settable = names.data.devices.filter { !DeviceKind.isCameraPart($0) && !words.features(of: $0, for: .action).isEmpty }
        let said = names.said(in: text), states = names.states(in: text)
        func able(_ states: Set<HomeLexicon.Polarity>) -> [Device] { settable.filter { canDo(states, $0) } }
        if let topic = HomeLexicon.impossible(in: text, among: ImpossibleTopic.actions), said.kinds.isEmpty { return .nothing(.impossible(topic)) }

        if !HomeLexicon.everything.isMissing(in: text), said.kinds.isEmpty {
            let all = able(states.isEmpty ? [.off] : states).filter { DeviceKind.everything.contains($0.type) }
            let found = names.fitting(said, text, among: all)
            return found.isEmpty ? .nothing(.notUnderstood) : .devices(found, said.unknown.isEmpty ? nil : .guess)
        }
        // "lock the door" needs no name where there is one lock, and "lock up"
        // is all of them
        let locks = able(states.intersection([.locked, .unlocked]))
        if locks.count == 1 { return .devices(locks, names.isElsewhere(locks, text) ? .guess : nil) }
        if !HomeLexicon.lockUp.isMissing(in: text) { return .devices(locks, nil) }

        let kind = impliedKind(text)
        if said.isEmpty {
            // "brighter", "and set it to 60%": says what, but not with what
            if hasPrevious, last.isEmpty || kind.map({ kind in last.contains(where: kind.fits) }) ?? true { return .same }
            if let kind { return only(settable.filter(kind.fits)) }
            return locks.isEmpty ? try await guess(text, []) : only(locks)
        }

        // The sort of device that the words are about goes first
        // "warm up", "dim down": not a blind
        let wanted = kind == nil ? states : states.subtracting([.open, .closed])
        // "put the alarm on away"
        let isAble = { (device: Device) in wanted.isEmpty || canDo(wanted, device) || device.type == ServiceTypes.securitySystem }
        let isRoom = said.kinds.isEmpty && names.isRoomOnly(said)
        let likely = said.kinds.isEmpty ? kind ?? (isRoom && !states.isDisjoint(with: [.on, .off]) ? DeviceKind.of(.light) : nil) : nil
        var found = names.find(text, among: settable.filter { likely?.fits($0) ?? true }, isAble: isAble)
        if likely != nil {
            switch found {
            // "turn off the kitchen" may mean more than its lights
            case .devices(let lights, isSure: true) where kind == nil: found = .devices(lights, isSure: false)
            case .devices, .oneOf: break
            case .missing, .unclear, .nothing: found = names.find(text, among: settable, isAble: isAble)
            }
        }
        // "turn the heating up to 22" opens nothing
        if case .unclear = found, states.isSubset(of: [.open, .closed]) { found = names.find(text, among: settable) { _ in true } }
        switch found {
        case .devices(let devices, let isSure): return .devices(devices, isSure ? nil : .guess)
        case .oneOf(let equals): return only(equals)
        case .missing: return .nothing(.missing)
        case .unclear(let near): return try await guess(text, near)
        case .nothing: return .nothing(.notUnderstood)
        }
    }

    /// One of them, if there are few enough to ask.
    private func only(_ devices: [Device]) -> Target {
        switch devices.count {
        case 0: return .nothing(.missing)
        case 1: return .devices(devices, nil)
        case ...Self.mostChoices: return .oneOf(devices)
        default: return .nothing(.notUnderstood)
        }
    }

    private static let mostChoices = 8

    /// What the model thinks is always asked, and only about what is like the
    /// words: it would find something in any list.
    private func guess(_ text: String, _ near: [Device]) async throws -> Target {
        let scenes = names.scenes(like: text)
        guard !near.isEmpty || !scenes.isEmpty else { return .nothing(.notUnderstood) }
        let options = TargetOption.options(Array(near.prefix(DescriberChooser.mostDevices)), scenes, names: names)
        switch try await chooser.choose(text, options)?.meaning {
        case .device(let device)?: return .devices([device], .guess)
        case .scene(let id)?: return .scene(id)
        case .nothing?, nil: return .nothing(.notUnderstood)
        }
    }

    /// "dim the kitchen" is about lights, "21 degrees" about heating.
    private func impliedKind(_ text: String) -> DeviceKind? {
        func says(_ pattern: SentencePattern) -> Bool { !pattern.isMissing(in: text) }
        if says(HomeLexicon.dim) || HomeLexicon.color(in: text) != nil { return .of(.light) }
        if says(HomeLexicon.coolDown) { return .of(.airConditioner) }
        return says(HomeLexicon.warmUp) || says(HomeLexicon.degrees) ? .of(.heating) : nil
    }

    private func canDo(_ states: Set<HomeLexicon.Polarity>, _ device: Device) -> Bool {
        CommandOption.options(device, words: words).contains { $0.polarity.map(states.contains) ?? false }
            || states.contains(.on) && writable(CharacteristicTypes.targetHeatingCoolingState, of: device) != nil
    }

    // MARK: - What

    /// What the words say, but not of which device.
    private struct Said {
        let states: Set<HomeLexicon.Polarity>
        let numbers: [Double]
        let color: NamedColor?
        let isPercent: Bool, isDegrees: Bool, isDim: Bool, isWarm: Bool, isCool: Bool
        /// "a bit brighter", "by 20%"
        let isRelative: Bool
        /// As HomeKit counts them.
        let alarmMode: Double?

        init(_ text: String, _ devices: [Device], _ names: HomeNames, hasLength: Bool) {
            func says(_ pattern: SentencePattern) -> Bool { !pattern.isMissing(in: text) }
            // "the pump for two hours": on
            let said = names.states(in: text)
            states = said.isEmpty && hasLength ? [.on] : said
            let numbers = HomeNames.numbers(in: text, of: devices.first)
            let parts = [(HomeLexicon.threeQuarters, 75.0), (HomeLexicon.quarter, 25), (HomeLexicon.half, 50), (HomeLexicon.full, 100)]
            let part = parts.first { says($0.0) }?.1
            isDim = says(HomeLexicon.dim)
            isPercent = says(HomeLexicon.perCent) || part != nil || isDim
            self.numbers = numbers.isEmpty ? [part].compactMap { $0 } : numbers
            let ownColor = devices.first.flatMap { HomeLexicon.color(in: $0.name) }
            color = HomeLexicon.color(in: text).flatMap { $0 == ownColor ? nil : $0 }
            isDegrees = says(HomeLexicon.degrees)
            isWarm = says(HomeLexicon.warmUp) || !DeviceKind.of(.heating).words.isMissing(in: text)
            isCool = says(HomeLexicon.coolDown)
            isRelative = says(HomeLexicon.more)
            alarmMode = HomeLexicon.alarmModes.first { says($0.pattern) }?.value
        }
    }

    /// - Returns: what to do with all of them, and with any one.
    private func actions(_ text: String, _ devices: [Device], hasLength: Bool) async throws -> ([Action], DescribedPart.Doubt?, (Device) -> [Action]) {
        let said = Said(text, devices, names, hasLength: hasLength)
        let plain = devices.map { actions(said, on: $0) }
        if plain.contains(where: { !$0.actions.isEmpty }) {
            let number = said.numbers.count > 1 ? DescribedPart.Doubt.guess : nil
            let doubt = plain.compactMap(\.doubt).first ?? (plain.contains { $0.actions.isEmpty } ? .unsupported : number)
            return (plain.flatMap(\.actions), doubt, { actions(said, on: $0).actions })
        }

        var options: [CommandOption] = []
        for option in devices.flatMap({ CommandOption.options($0, words: words) }) where !options.contains(where: { $0.label == option.label }) {
            options.append(option)
        }
        guard let chosen = try await chooser.choose(text, options) else { return ([], nil, { _ in [] }) }
        // A colour that the words don't know: "lavender"
        var color: NamedColor?
        if chosen.meaning == .color {
            guard let named = try await chooser.choose(text, NamedColor.allCases) else { return ([], nil, { _ in [] }) }
            color = named
        }
        let one = { (device: Device) -> [Action] in
            switch CommandOption.options(device, words: words).first(where: { $0.label == chosen.label })?.meaning {
            case .set(let type, let value)?: return set(type, value, on: device)
            case .number(let type)?: return number(type, nil, on: device)
            case .color?: return color.map { colored($0, nil, device).0 } ?? []
            case nil: return []
            }
        }
        var doubt: DescribedPart.Doubt?
        if case .number = chosen.meaning { doubt = .numberMissing }
        if color != nil, !devices.allSatisfy({ isWritable(CharacteristicTypes.hue, $0) }) { doubt = .unsupported }
        // Neither on nor off was said, nor the alarm's mode, nor what to do with
        // a number, nor a colour that the words know
        if chosen.polarity != nil || !said.numbers.isEmpty || !isNamed(chosen, in: text) || color != nil { doubt = doubt ?? .guess }
        return (devices.flatMap(one), doubt, one)
    }

    /// Whether the words have the option's own word: "away", "night", "cool".
    private func isNamed(_ option: CommandOption, in text: String) -> Bool {
        guard case .set(let type, let value) = option.meaning, let state = DeviceFeature.known(type)?.state(value) else { return true }
        return WordSet(state.word).words.contains(where: WordSet(text).hasSimilar)
    }

    /// What the words say plainly.
    private func actions(_ said: Said, on device: Device) -> (actions: [Action], doubt: DescribedPart.Doubt?) {
        if device.type == ServiceTypes.securitySystem {
            // "arm the alarm" doesn't say how
            return (set(CharacteristicTypes.securitySystemTargetState, said.alarmMode ?? 1, on: device), said.alarmMode == nil ? .guess : nil)
        }
        let number = said.isRelative ? nil : said.numbers.first
        let isOff = said.states.contains(.off)
        if !isOff, let color = said.color, device.type == ServiceTypes.lightbulb { return colored(color, number, device) }
        if !isOff, let type = amount(said, device) {
            let on = said.isWarm || said.isCool ? warmed(said, device) : []
            if let number { return (on + self.number(type, number, on: device), isWritable(type, device) ? nil : .unsupported) }
            if said.isRelative || said.isDim { return (self.number(type, nil, on: device), isWritable(type, device) ? (said.isRelative ? .relative : .numberMissing) : .unsupported) }
        }
        if !isOff, said.isWarm || said.isCool {
            let warmed = warmed(said, device)
            if !warmed.isEmpty { return (warmed, nil) }
            // A heater in a socket
            if said.isWarm, said.states.isEmpty { return (set(CharacteristicTypes.powerState, 1, on: device) + set(CharacteristicTypes.active, 1, on: device), nil) }
        }
        for option in CommandOption.options(device, words: words) {
            guard let polarity = option.polarity, said.states.contains(polarity), case .set(let type, let value) = option.meaning else { continue }
            return (set(type, value, on: device), nil)
        }
        // A thermostat has modes, and no "on"
        if said.states.contains(.on) { return (set(CharacteristicTypes.targetHeatingCoolingState, 1, on: device), .guess) }
        return ([], nil)
    }

    private func colored(_ color: NamedColor, _ number: Double?, _ device: Device) -> ([Action], DescribedPart.Doubt?) {
        let on = set(CharacteristicTypes.powerState, 1, on: device) + (number.map { set(CharacteristicTypes.brightness, $0, on: device) } ?? [])
        guard isWritable(CharacteristicTypes.hue, device) else { return (on, .unsupported) }
        let (hue, saturation) = color.hueAndSaturation
        return (on + set(CharacteristicTypes.hue, hue, on: device) + set(CharacteristicTypes.saturation, saturation, on: device), nil)
    }

    /// What a number is about, or "dimmer": of an air conditioner also the one
    /// that it goes by now.
    private func amount(_ said: Said, _ device: Device) -> String? {
        switch device.type {
        case ServiceTypes.lightbulb: return CharacteristicTypes.brightness
        case ServiceTypes.windowCovering: return CharacteristicTypes.targetPosition
        case ServiceTypes.thermostat where !said.isPercent: return CharacteristicTypes.targetTemperature
        case ServiceTypes.heaterCooler where !said.isPercent:
            let isCooling = said.isCool || !said.isWarm && device.characteristics.first { $0.type == CharacteristicTypes.targetHeaterCoolerState }?.value != 1
            let types = [CharacteristicTypes.coolingThresholdTemperature, CharacteristicTypes.heatingThresholdTemperature]
            return (isCooling ? types : types.reversed()).first { isWritable($0, device) }
        default:
            return isWritable(CharacteristicTypes.rotationSpeed, device) ? CharacteristicTypes.rotationSpeed : nil
        }
    }

    /// On, and in the right mode: setting a temperature alone starts nothing.
    private func warmed(_ said: Said, _ device: Device) -> [Action] {
        switch device.type {
        case ServiceTypes.heaterCooler:
            return set(CharacteristicTypes.active, 1, on: device) + set(CharacteristicTypes.targetHeaterCoolerState, said.isCool ? 2 : 1, on: device)
        case ServiceTypes.thermostat where said.states.contains(.on) || said.numbers.isEmpty:
            return set(CharacteristicTypes.targetHeatingCoolingState, said.isCool ? 2 : 1, on: device)
        default:
            return []
        }
    }

    // MARK: - Characteristics

    private func writable(_ type: String, of device: Device) -> HomeAutomationData.Characteristic? {
        device.characteristics.first { $0.type == type && $0.isWritable }
    }

    private func isWritable(_ type: String, _ device: Device) -> Bool { writable(type, of: device) != nil }

    private func set(_ type: String, _ value: Double, on device: Device) -> [Action] {
        writable(type, of: device).map { [.set(characteristic: $0.id, value: value)] } ?? []
    }

    /// A brightness alone wouldn't turn a light on, nor a speed a fan.
    private func number(_ type: String, _ number: Double?, on device: Device) -> [Action] {
        let on = [CharacteristicTypes.brightness, CharacteristicTypes.rotationSpeed].contains(type)
            ? set(CharacteristicTypes.powerState, 1, on: device) + set(CharacteristicTypes.active, 1, on: device) : []
        guard let characteristic = writable(type, of: device), let feature = DeviceFeature.known(type), case .number(let unit) = feature.kind else { return on }
        // "70" can only be Fahrenheit, whatever this Mac is set to
        let value = number.map { number -> Double in
            if case .celsius = unit, (45...100).contains(unit.stored(number)) { return (TemperatureFormatter.fahrenheitToCelsius(number) * 2).rounded() / 2 }
            return unit.stored(number)
        }
        return on + set(type, value ?? HomeAutomationDraft.firstValue(characteristic, feature), on: device)
    }
}

extension CommandOption {
    fileprivate var polarity: HomeLexicon.Polarity? {
        if case .set(let type, let value) = meaning { return HomeLexicon.Polarity(type: type, value: value) }
        return nil
    }
}
