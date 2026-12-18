//
//  DescriberOptions.swift
//  macOSBridge
//
//  What words in a sentence can mean in this home. The model chooses among
//  these, so it can't make anything up
//

import Foundation

/// Something people ask for that HomeKit doesn't know or do.
enum ImpossibleTopic {
    case weather, doorbell, phone, sleep, entertainment, message, shopping
    /// "every two hours"
    case interval

    static let circumstances: [ImpossibleTopic] = [.weather, .doorbell, .phone, .sleep, .entertainment]
    static let actions: [ImpossibleTopic] = [.message, .entertainment, .shopping]
}

/// The way out for the model when nothing fits.
private let somethingElse = String(localized: "describe.option.other", defaultValue: "Something else", bundle: .macOSBridge)

/// What can start an automation or limit it.
struct CircumstanceOption {

    enum Meaning {
        case movement(HomeAutomation.Movement)
        case presence(HomeAutomation.Presence)
        case time
        /// A change of a device, or a state it's in.
        case change(HomeAutomationData.Device, DeviceOption)
        case state(HomeAutomationData.Device, DeviceOption)
        case someDevice
        case nothing
    }

    let label: String
    let meaning: Meaning

    static let people: [CircumstanceOption] = [
        .init(label: String(localized: "describe.option.i_arrive", defaultValue: "I arrive home", bundle: .macOSBridge), meaning: .movement(.iArrive)),
        .init(label: String(localized: "describe.option.i_leave", defaultValue: "I leave home", bundle: .macOSBridge), meaning: .movement(.iLeave)),
        .init(label: String(localized: "describe.option.anyone_arrives", defaultValue: "Someone arrives home", bundle: .macOSBridge), meaning: .movement(.anyoneArrives)),
        .init(label: String(localized: "describe.option.first_arrives", defaultValue: "The first person arrives home", bundle: .macOSBridge), meaning: .movement(.firstArrives)),
        .init(label: String(localized: "describe.option.anyone_leaves", defaultValue: "Someone leaves home", bundle: .macOSBridge), meaning: .movement(.anyoneLeaves)),
        .init(label: String(localized: "describe.option.last_leaves", defaultValue: "The last person leaves, everyone has left", bundle: .macOSBridge), meaning: .movement(.lastLeaves)),
        .init(label: String(localized: "describe.option.i_am_home", defaultValue: "I am home", bundle: .macOSBridge), meaning: .presence(.iAmHome)),
        .init(label: String(localized: "describe.option.i_am_away", defaultValue: "I am away", bundle: .macOSBridge), meaning: .presence(.iAmAway)),
        .init(label: String(localized: "describe.option.someone_home", defaultValue: "Someone is home", bundle: .macOSBridge), meaning: .presence(.someoneHome)),
        .init(label: String(localized: "describe.option.nobody_home", defaultValue: "Nobody is home", bundle: .macOSBridge), meaning: .presence(.nobodyHome))
    ]

    var isAboutPeople: Bool {
        switch meaning {
        case .movement, .presence: return true
        default: return false
        }
    }

    /// About a number, such as a temperature.
    var isMeasured: Bool {
        switch meaning {
        case .change(_, let option), .state(_, let option):
            if case .state = option.kind { return false } else { return true }
        default:
            return false
        }
    }

    static let others: [CircumstanceOption] = [
        .init(label: String(localized: "describe.option.time", defaultValue: "A time of day", bundle: .macOSBridge), meaning: .time),
        .init(label: somethingElse, meaning: .nothing)
    ]

    static let someDevice = CircumstanceOption(
        label: String(localized: "describe.option.device", defaultValue: "A device or a sensor in the home", bundle: .macOSBridge),
        meaning: .someDevice
    )

    /// Both what can happen to it and what it can be like.
    static func options(_ device: HomeAutomationData.Device, names: HomeNames, words: HomeAutomationWords) -> [CircumstanceOption] {
        let name = words.macSensor(device)?.describedName ?? names.fullLabel(device)
        func label(_ group: String?, _ title: String) -> String {
            "\(name): \(group.map { "\($0) " } ?? "")\(HomeAutomationWords.inSentence(title))"
        }
        let changes = words.triggerOptions(device).flatMap { group in
            group.options.filter { $0.kind != .any }.map { CircumstanceOption(label: label(group.name, $0.title), meaning: .change(device, $0)) }
        }
        let states = words.conditionOptions(device).flatMap { group in
            group.options.filter { option in
                if case .compare(let comparison) = option.kind { return comparison == .above || comparison == .below }
                return true
            }.map { CircumstanceOption(label: label(group.name, $0.title), meaning: .state(device, $0)) }
        }
        return changes + states
    }
}

extension MacSensorKind {
    /// Says what people use it for.
    fileprivate var describedName: String {
        switch self {
        case .microphone: return String(localized: "describe.option.microphone", defaultValue: "This Mac's microphone (a call, a video meeting)", bundle: .macOSBridge)
        case .camera: return String(localized: "describe.option.camera", defaultValue: "This Mac's camera (a video meeting)", bundle: .macOSBridge)
        case .active: return String(localized: "describe.option.mac", defaultValue: "This Mac (someone works at it)", bundle: .macOSBridge)
        }
    }
}

/// What an action may be about, where the words name nothing here.
struct TargetOption {

    enum Meaning {
        case device(HomeAutomationData.Device)
        case scene(String)
        case nothing
    }

    let label: String
    let meaning: Meaning

    static func options(_ devices: [HomeAutomationData.Device], _ scenes: [HomeAutomationData.Scene], names: HomeNames) -> [TargetOption] {
        devices.map { .init(label: names.fullLabel($0), meaning: .device($0)) }
            + scenes.map {
                .init(label: String(localized: "describe.option.scene", defaultValue: "The scene \($0.name)", bundle: .macOSBridge), meaning: .scene($0.id))
            }
            + [.init(label: somethingElse, meaning: .nothing)]
    }
}

/// What to do with a device.
struct CommandOption {

    enum Meaning: Equatable {
        case set(type: String, value: Double)
        /// Needs a number from the sentence.
        case number(type: String)
        case color
    }

    let label: String
    let meaning: Meaning

    /// A light gets a colour and a brightness even if it has none, so that it
    /// can be said that it hasn't.
    static func options(_ device: HomeAutomationData.Device, words: HomeAutomationWords) -> [CommandOption] {
        var features = words.features(of: device, for: .action)
        if device.type == ServiceTypes.lightbulb {
            for type in [CharacteristicTypes.brightness, CharacteristicTypes.hue] where !features.contains(where: { $0.characteristic.type == type }) {
                DeviceFeature.known(type).map { features.append((.init(id: "", type: type, name: ""), $0)) }
            }
        }
        return features.flatMap { characteristic, feature -> [CommandOption] in
            let type = characteristic.type
            switch feature.kind {
            case .states(let states):
                return states.map { state in
                    .init(label: feature.name.map { "\($0): \(state.word)" } ?? state.change, meaning: .set(type: type, value: state.value))
                }
            case .number where type == CharacteristicTypes.targetPosition:
                return [
                    .init(label: String(localized: "home_automations.change.opens", defaultValue: "Opens", bundle: .macOSBridge), meaning: .set(type: type, value: 100)),
                    .init(label: String(localized: "home_automations.change.closes", defaultValue: "Closes", bundle: .macOSBridge), meaning: .set(type: type, value: 0)),
                    number(feature, type)
                ]
            case .number where type != CharacteristicTypes.colorTemperature:
                return [number(feature, type)]
            case .color where type == CharacteristicTypes.hue:
                return [.init(label: feature.name ?? "", meaning: .color)]
            default:
                return []
            }
        }
    }

    private static func number(_ feature: DeviceFeature, _ type: String) -> CommandOption {
        .init(
            label: String(localized: "describe.option.number", defaultValue: "\(feature.name ?? ""): a number", bundle: .macOSBridge),
            meaning: .number(type: type)
        )
    }
}

/// The colours people name, as HomeKit stores them.
enum NamedColor: CaseIterable {
    case red, orange, yellow, green, turquoise, blue, purple, pink, warmWhite, coldWhite

    var label: String {
        switch self {
        case .red: return String(localized: "describe.color.red", defaultValue: "Red", bundle: .macOSBridge)
        case .orange: return String(localized: "describe.color.orange", defaultValue: "Orange", bundle: .macOSBridge)
        case .yellow: return String(localized: "describe.color.yellow", defaultValue: "Yellow", bundle: .macOSBridge)
        case .green: return String(localized: "describe.color.green", defaultValue: "Green", bundle: .macOSBridge)
        case .turquoise: return String(localized: "describe.color.turquoise", defaultValue: "Turquoise, cyan", bundle: .macOSBridge)
        case .blue: return String(localized: "describe.color.blue", defaultValue: "Blue", bundle: .macOSBridge)
        case .purple: return String(localized: "describe.color.purple", defaultValue: "Purple, violet", bundle: .macOSBridge)
        case .pink: return String(localized: "describe.color.pink", defaultValue: "Pink", bundle: .macOSBridge)
        case .warmWhite: return String(localized: "describe.color.warm_white", defaultValue: "Warm white", bundle: .macOSBridge)
        case .coldWhite: return String(localized: "describe.color.cold_white", defaultValue: "White, cold white", bundle: .macOSBridge)
        }
    }

    var hueAndSaturation: (hue: Double, saturation: Double) {
        switch self {
        case .red: return (0, 100)
        case .orange: return (30, 100)
        case .yellow: return (55, 100)
        case .green: return (120, 100)
        case .turquoise: return (180, 100)
        case .blue: return (240, 100)
        case .purple: return (275, 100)
        case .pink: return (325, 70)
        case .warmWhite: return (30, 40)
        case .coldWhite: return (0, 0)
        }
    }
}
