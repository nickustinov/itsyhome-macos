//
//  DeviceFeature.swift
//  macOSBridge
//
//  What a HomeKit characteristic means to people, and what an automation can
//  do with it
//

import Foundation

/// Kinds that the app's other parts don't use.
enum AutomationCharacteristicTypes {
    static let buttonPress = "00000073-0000-1000-8000-0026BB765291"
    static let lightLevel = "0000006B-0000-1000-8000-0026BB765291"
    static let batteryLevel = "00000068-0000-1000-8000-0026BB765291"
}

struct DeviceFeature {

    struct Uses: OptionSet {
        let rawValue: Int
        static let trigger = Uses(rawValue: 1)
        static let condition = Uses(rawValue: 2)
        static let action = Uses(rawValue: 4)
        static let sensing: Uses = [.trigger, .condition]
        static let all: Uses = [.trigger, .condition, .action]
    }

    /// A value that has a name of its own.
    struct State: Equatable {
        let value: Double
        /// "Opens"
        let change: String
        /// "Is open"
        let condition: String
        /// "Open"
        let word: String
    }

    enum Unit {
        case percent, celsius, lux, ppm, microgramsPerCubicMeter, kelvin, plain
    }

    enum Kind {
        case states([State])
        case number(Unit)
        /// Hue or saturation, which are only ever set together.
        case color
    }

    /// Nil where the device's name says it all: "Hall light turns on".
    let name: String?
    let kind: Kind
    let uses: Uses

    var states: [State] {
        if case .states(let states) = kind { return states }
        return []
    }

    func state(_ value: Double) -> State? {
        states.first { $0.value == value }
    }

    // MARK: - Known kinds

    /// - Parameter isThisMac: one of the sensors this Mac shares, which
    ///   HomeKit knows as occupancy.
    static func known(_ type: String, isThisMac: Bool = false) -> DeviceFeature? {
        switch type {
        case CharacteristicTypes.powerState, CharacteristicTypes.active:
            return .init(name: nil, kind: .states(Words.onOff), uses: .all)
        case CharacteristicTypes.brightness:
            return .init(name: Words.brightness, kind: .number(.percent), uses: .all)
        case CharacteristicTypes.hue, CharacteristicTypes.saturation:
            return .init(name: Words.color, kind: .color, uses: .action)
        case CharacteristicTypes.colorTemperature:
            return .init(name: Words.colorTemperature, kind: .number(.kelvin), uses: .action)
        case CharacteristicTypes.currentTemperature:
            return .init(name: Words.temperature, kind: .number(.celsius), uses: .sensing)
        case CharacteristicTypes.targetTemperature:
            return .init(name: Words.targetTemperature, kind: .number(.celsius), uses: .all)
        case CharacteristicTypes.heatingThresholdTemperature:
            return .init(name: Words.heatTo, kind: .number(.celsius), uses: .all)
        case CharacteristicTypes.coolingThresholdTemperature:
            return .init(name: Words.coolTo, kind: .number(.celsius), uses: .all)
        case CharacteristicTypes.currentRelativeHumidity:
            return .init(name: Words.humidity, kind: .number(.percent), uses: .sensing)
        case AutomationCharacteristicTypes.lightLevel:
            return .init(name: Words.lightLevel, kind: .number(.lux), uses: .sensing)
        case AutomationCharacteristicTypes.batteryLevel:
            return .init(name: Words.battery, kind: .number(.percent), uses: .sensing)
        case CharacteristicTypes.carbonDioxideLevel:
            return .init(name: "CO₂", kind: .number(.ppm), uses: .sensing)
        case CharacteristicTypes.carbonMonoxideLevel:
            return .init(name: "CO", kind: .number(.ppm), uses: .sensing)
        case CharacteristicTypes.vocDensity:
            return .init(name: "VOC", kind: .number(.microgramsPerCubicMeter), uses: .sensing)
        case CharacteristicTypes.currentPosition:
            return .init(name: Words.position, kind: .number(.percent), uses: .sensing)
        case CharacteristicTypes.targetPosition:
            return .init(name: Words.position, kind: .number(.percent), uses: .action)
        case CharacteristicTypes.rotationSpeed:
            return .init(name: Words.speed, kind: .number(.percent), uses: .all)
        case CharacteristicTypes.contactSensorState:
            return .init(name: nil, kind: .states(Words.openClosed(open: 1)), uses: .sensing)
        case CharacteristicTypes.currentDoorState:
            return .init(name: nil, kind: .states(Words.openClosed(open: 0)), uses: .sensing)
        case CharacteristicTypes.targetDoorState:
            return .init(name: nil, kind: .states(Words.openClosed(open: 0)), uses: .action)
        case CharacteristicTypes.lockCurrentState:
            return .init(name: nil, kind: .states(Words.locks), uses: .sensing)
        case CharacteristicTypes.lockTargetState:
            return .init(name: nil, kind: .states(Words.locks), uses: .action)
        case CharacteristicTypes.motionDetected:
            return .init(name: nil, kind: .states(Words.motion), uses: .sensing)
        case CharacteristicTypes.occupancyDetected:
            return .init(name: nil, kind: .states(isThisMac ? Words.use : Words.occupancy), uses: .sensing)
        case CharacteristicTypes.smokeDetected:
            return .init(name: nil, kind: .states(Words.smoke), uses: .sensing)
        case CharacteristicTypes.leakDetected:
            return .init(name: nil, kind: .states(Words.leak), uses: .sensing)
        case CharacteristicTypes.carbonMonoxideDetected:
            return .init(name: nil, kind: .states(Words.gas(clear: String(localized: "sensor.state.carbon_monoxide.off", defaultValue: "Clear", bundle: .macOSBridge))), uses: .sensing)
        case CharacteristicTypes.carbonDioxideDetected:
            return .init(name: nil, kind: .states(Words.gas(clear: String(localized: "sensor.state.carbon_dioxide.off", defaultValue: "Clear", bundle: .macOSBridge))), uses: .sensing)
        case AutomationCharacteristicTypes.buttonPress:
            return .init(name: nil, kind: .states(Words.presses), uses: .trigger)
        case CharacteristicTypes.airQuality:
            return .init(name: Words.airQuality, kind: .states(Words.airQualities), uses: .sensing)
        case CharacteristicTypes.securitySystemCurrentState:
            return .init(name: nil, kind: .states(Words.security + [Words.triggered]), uses: .sensing)
        case CharacteristicTypes.securitySystemTargetState:
            return .init(name: nil, kind: .states(Words.security), uses: .action)
        case CharacteristicTypes.targetHeatingCoolingState:
            return .init(name: Words.mode, kind: .states(Words.thermostatModes), uses: .all)
        case CharacteristicTypes.targetHeaterCoolerState:
            return .init(name: Words.mode, kind: .states(Words.climateModes), uses: .all)
        default:
            return nil
        }
    }
}

// MARK: - Words

private enum Words {

    typealias State = DeviceFeature.State

    static let brightness = String(localized: "home_automations.feature.brightness", defaultValue: "Brightness", bundle: .macOSBridge)
    static let color = String(localized: "home_automations.feature.color", defaultValue: "Colour", bundle: .macOSBridge)
    static let colorTemperature = String(localized: "home_automations.feature.color_temperature", defaultValue: "Colour temperature", bundle: .macOSBridge)
    static let temperature = String(localized: "device.sensor.temperature", defaultValue: "Temperature", bundle: .macOSBridge)
    static let targetTemperature = String(localized: "home_automations.feature.target_temperature", defaultValue: "Target temperature", bundle: .macOSBridge)
    static let heatTo = String(localized: "home_automations.feature.heat_to", defaultValue: "Heat to", bundle: .macOSBridge)
    static let coolTo = String(localized: "home_automations.feature.cool_to", defaultValue: "Cool to", bundle: .macOSBridge)
    static let humidity = String(localized: "device.sensor.humidity", defaultValue: "Humidity", bundle: .macOSBridge)
    static let lightLevel = String(localized: "home_automations.feature.light_level", defaultValue: "Light level", bundle: .macOSBridge)
    static let battery = String(localized: "home_automations.feature.battery", defaultValue: "Battery", bundle: .macOSBridge)
    static let position = String(localized: "home_automations.feature.position", defaultValue: "Position", bundle: .macOSBridge)
    static let speed = String(localized: "home_automations.feature.speed", defaultValue: "Speed", bundle: .macOSBridge)
    static let airQuality = String(localized: "home_automations.feature.air_quality", defaultValue: "Air quality", bundle: .macOSBridge)
    static let mode = String(localized: "home_automations.feature.mode", defaultValue: "Mode", bundle: .macOSBridge)

    static let onOff = [
        State(
            value: 1,
            change: String(localized: "home_automations.change.turns_on", defaultValue: "Turns on", bundle: .macOSBridge),
            condition: String(localized: "home_automations.state.is_on", defaultValue: "Is on", bundle: .macOSBridge),
            word: String(localized: "device.sensor.on", defaultValue: "On", bundle: .macOSBridge)
        ),
        State(
            value: 0,
            change: String(localized: "home_automations.change.turns_off", defaultValue: "Turns off", bundle: .macOSBridge),
            condition: String(localized: "home_automations.state.is_off", defaultValue: "Is off", bundle: .macOSBridge),
            word: String(localized: "device.sensor.off", defaultValue: "Off", bundle: .macOSBridge)
        )
    ]

    static func openClosed(open: Double) -> [State] {
        [
            State(
                value: open,
                change: String(localized: "home_automations.change.opens", defaultValue: "Opens", bundle: .macOSBridge),
                condition: String(localized: "home_automations.state.is_open", defaultValue: "Is open", bundle: .macOSBridge),
                word: String(localized: "device.door.open", defaultValue: "Open", bundle: .macOSBridge)
            ),
            State(
                value: 1 - open,
                change: String(localized: "home_automations.change.closes", defaultValue: "Closes", bundle: .macOSBridge),
                condition: String(localized: "home_automations.state.is_closed", defaultValue: "Is closed", bundle: .macOSBridge),
                word: String(localized: "device.door.closed", defaultValue: "Closed", bundle: .macOSBridge)
            )
        ]
    }

    static let locks = [
        State(
            value: 1,
            change: String(localized: "home_automations.change.locks", defaultValue: "Locks", bundle: .macOSBridge),
            condition: String(localized: "home_automations.state.is_locked", defaultValue: "Is locked", bundle: .macOSBridge),
            word: String(localized: "device.lock.locked", defaultValue: "Locked", bundle: .macOSBridge)
        ),
        State(
            value: 0,
            change: String(localized: "home_automations.change.unlocks", defaultValue: "Unlocks", bundle: .macOSBridge),
            condition: String(localized: "home_automations.state.is_unlocked", defaultValue: "Is unlocked", bundle: .macOSBridge),
            word: String(localized: "device.lock.unlocked", defaultValue: "Unlocked", bundle: .macOSBridge)
        )
    ]

    private static let stopsDetecting = String(localized: "home_automations.change.stops_detecting", defaultValue: "Stops detecting", bundle: .macOSBridge)

    static let motion = [
        State(
            value: 1,
            change: String(localized: "home_automations.change.detects_motion", defaultValue: "Detects motion", bundle: .macOSBridge),
            condition: String(localized: "home_automations.state.detects_motion", defaultValue: "Motion detected", bundle: .macOSBridge),
            word: String(localized: "sensor.state.motion.on", defaultValue: "Motion", bundle: .macOSBridge)
        ),
        State(
            value: 0,
            change: stopsDetecting,
            condition: String(localized: "home_automations.state.no_motion", defaultValue: "No motion", bundle: .macOSBridge),
            word: String(localized: "sensor.state.motion.off", defaultValue: "Clear", bundle: .macOSBridge)
        )
    ]

    static let occupancy = [
        State(
            value: 1,
            change: String(localized: "home_automations.change.becomes_occupied", defaultValue: "Becomes occupied", bundle: .macOSBridge),
            condition: String(localized: "home_automations.state.is_occupied", defaultValue: "Is occupied", bundle: .macOSBridge),
            word: String(localized: "sensor.state.occupancy.on", defaultValue: "Occupied", bundle: .macOSBridge)
        ),
        State(
            value: 0,
            change: String(localized: "home_automations.change.becomes_vacant", defaultValue: "Becomes vacant", bundle: .macOSBridge),
            condition: String(localized: "home_automations.state.is_vacant", defaultValue: "Is vacant", bundle: .macOSBridge),
            word: String(localized: "sensor.state.occupancy.off", defaultValue: "Clear", bundle: .macOSBridge)
        )
    ]

    /// This Mac's microphone and camera, and the Mac itself.
    static let use = [
        State(
            value: 1,
            change: String(localized: "home_automations.change.starts_being_used", defaultValue: "Starts being used", bundle: .macOSBridge),
            condition: String(localized: "home_automations.state.is_in_use", defaultValue: "Is in use", bundle: .macOSBridge),
            word: MacSensorKind.stateWord(isInUse: true)
        ),
        State(
            value: 0,
            change: String(localized: "home_automations.change.stops_being_used", defaultValue: "Stops being used", bundle: .macOSBridge),
            condition: String(localized: "home_automations.state.is_not_in_use", defaultValue: "Is not in use", bundle: .macOSBridge),
            word: MacSensorKind.stateWord(isInUse: false)
        )
    ]

    static let smoke = [
        State(
            value: 1,
            change: String(localized: "home_automations.change.detects_smoke", defaultValue: "Detects smoke", bundle: .macOSBridge),
            condition: String(localized: "home_automations.state.smoke_detected", defaultValue: "Smoke detected", bundle: .macOSBridge),
            word: String(localized: "sensor.state.smoke.on", defaultValue: "Smoke", bundle: .macOSBridge)
        ),
        State(
            value: 0,
            change: stopsDetecting,
            condition: String(localized: "home_automations.state.no_smoke", defaultValue: "No smoke", bundle: .macOSBridge),
            word: String(localized: "sensor.state.smoke.off", defaultValue: "Clear", bundle: .macOSBridge)
        )
    ]

    static let leak = [
        State(
            value: 1,
            change: String(localized: "home_automations.change.detects_leak", defaultValue: "Detects leak", bundle: .macOSBridge),
            condition: String(localized: "home_automations.state.leak_detected", defaultValue: "Leak detected", bundle: .macOSBridge),
            word: String(localized: "sensor.state.leak.on", defaultValue: "Leak", bundle: .macOSBridge)
        ),
        State(
            value: 0,
            change: stopsDetecting,
            condition: String(localized: "home_automations.state.no_leak", defaultValue: "No leak", bundle: .macOSBridge),
            word: String(localized: "sensor.state.leak.off", defaultValue: "Dry", bundle: .macOSBridge)
        )
    ]

    /// Carbon monoxide and dioxide; the sensor's name tells which.
    /// - Parameter clear: the menu's word for each gas, which some languages name ("Brak CO₂").
    static func gas(clear: String) -> [State] {
        [
            State(
                value: 1,
                change: String(localized: "home_automations.change.level_gets_high", defaultValue: "Level gets too high", bundle: .macOSBridge),
                condition: String(localized: "home_automations.state.level_high", defaultValue: "Level is too high", bundle: .macOSBridge),
                word: String(localized: "home_automations.state.level_high", defaultValue: "Level is too high", bundle: .macOSBridge)
            ),
            State(
                value: 0,
                change: String(localized: "home_automations.change.level_gets_normal", defaultValue: "Level gets back to normal", bundle: .macOSBridge),
                condition: String(localized: "home_automations.state.level_normal", defaultValue: "Level is normal", bundle: .macOSBridge),
                word: clear
            )
        ]
    }

    static let presses = [
        press(0, String(localized: "home_automations.change.single_press", defaultValue: "Single press", bundle: .macOSBridge)),
        press(1, String(localized: "home_automations.change.double_press", defaultValue: "Double press", bundle: .macOSBridge)),
        press(2, String(localized: "home_automations.change.long_press", defaultValue: "Long press", bundle: .macOSBridge))
    ]

    private static func press(_ value: Double, _ name: String) -> State {
        State(value: value, change: name, condition: name, word: name)
    }

    /// States with nothing but a name: "Changes to away", "Is away".
    private static func named(_ value: Double, _ name: String) -> State {
        State(
            value: value,
            change: String(localized: "home_automations.change.changes_to", defaultValue: "Changes to \(name)", bundle: .macOSBridge),
            condition: String(localized: "home_automations.state.is", defaultValue: "Is \(name)", bundle: .macOSBridge),
            word: name
        )
    }

    static let security = [
        named(0, String(localized: "device.security.stay", defaultValue: "Stay", bundle: .macOSBridge)),
        named(1, String(localized: "device.security.away", defaultValue: "Away", bundle: .macOSBridge)),
        named(2, String(localized: "device.security.night", defaultValue: "Night", bundle: .macOSBridge)),
        named(3, String(localized: "device.security.off", defaultValue: "Off", bundle: .macOSBridge))
    ]

    static let triggered = State(
        value: 4,
        change: String(localized: "home_automations.change.alarm_starts", defaultValue: "Alarm goes off", bundle: .macOSBridge),
        condition: String(localized: "home_automations.state.alarm", defaultValue: "Alarm is going off", bundle: .macOSBridge),
        word: String(localized: "home_automations.state.alarm", defaultValue: "Alarm is going off", bundle: .macOSBridge)
    )

    static let airQualities = [
        named(1, String(localized: "device.sensor.air_quality.excellent", defaultValue: "Excellent", bundle: .macOSBridge)),
        named(2, String(localized: "device.sensor.air_quality.good", defaultValue: "Good", bundle: .macOSBridge)),
        named(3, String(localized: "device.sensor.air_quality.fair", defaultValue: "Fair", bundle: .macOSBridge)),
        named(4, String(localized: "device.sensor.air_quality.inferior", defaultValue: "Inferior", bundle: .macOSBridge)),
        named(5, String(localized: "device.sensor.air_quality.poor", defaultValue: "Poor", bundle: .macOSBridge))
    ]

    private static let off = String(localized: "device.climate.off", defaultValue: "Off", bundle: .macOSBridge)
    private static let heat = String(localized: "device.climate.heat", defaultValue: "Heat", bundle: .macOSBridge)
    private static let cool = String(localized: "device.climate.cool", defaultValue: "Cool", bundle: .macOSBridge)
    private static let auto = String(localized: "device.climate.auto", defaultValue: "Auto", bundle: .macOSBridge)

    static let thermostatModes = [named(0, off), named(1, heat), named(2, cool), named(3, auto)]
    static let climateModes = [named(0, auto), named(1, heat), named(2, cool)]
}

// MARK: - Numbers

extension DeviceFeature.Unit {

    /// As shown and typed: temperatures follow the user's unit, and HomeKit
    /// counts the colour of light in mireds.
    func shown(_ value: Double) -> Double {
        switch self {
        case .celsius where TemperatureFormatter.usesFahrenheit: return TemperatureFormatter.celsiusToFahrenheit(value)
        case .kelvin: return value > 0 ? (10_000 / value).rounded() * 100 : 0
        default: return value
        }
    }

    func stored(_ shown: Double) -> Double {
        switch self {
        case .celsius where TemperatureFormatter.usesFahrenheit: return TemperatureFormatter.fahrenheitToCelsius(shown)
        case .kelvin: return shown > 0 ? (1_000_000 / shown).rounded() : 0
        default: return shown
        }
    }

    var symbol: String {
        switch self {
        case .percent: return "%"
        case .celsius: return TemperatureFormatter.usesFahrenheit ? "°F" : "°C"
        case .lux: return "lux"
        case .ppm: return "ppm"
        case .microgramsPerCubicMeter: return "µg/m³"
        case .kelvin: return "K"
        case .plain: return ""
        }
    }

    func text(_ value: Double) -> String {
        let number = shown(value).formatted(.number.precision(.fractionLength(0...1)))
        switch self {
        case .percent: return (shown(value) / 100).formatted(.percent.precision(.fractionLength(0...1)))
        case .plain: return number
        default: return number + "\u{A0}" + symbol
        }
    }
}
