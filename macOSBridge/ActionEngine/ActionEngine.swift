//
//  ActionEngine.swift
//  macOSBridge
//
//  Unified API for executing HomeKit actions
//

import Foundation

// MARK: - Action types

enum Action: Equatable {
    // Power
    case toggle
    case turnOn
    case turnOff

    // Brightness (0-100)
    case setBrightness(Int)

    // Color
    case setColor(hue: Double, saturation: Double)
    case setColorTemp(mired: Int)

    // Position (blinds, 0-100)
    case setPosition(Int)

    // Fan speed (0-100)
    case setSpeed(Int)

    // Thermostat
    case setTargetTemp(Double)
    // Mode is a string so HA-specific values ("heat_cool", "dry", "fan_only")
    // pass through alongside the standard HK four (off/heat/cool/auto).
    // executeThermostatMode validates against per-device availability.
    case setMode(String)
    // Auto-mode thermostats and AC heater-coolers use two setpoints
    // (lo = heatingThresholdTemperature, hi = coolingThresholdTemperature)
    // instead of a single targetTemperature.
    case setHeatingThreshold(Double)
    case setCoolingThreshold(Double)

    // Lock
    case lock
    case unlock

    // Security system
    case arm(SecurityMode)
    case disarm

    // Scene
    case executeScene
}

enum ThermostatMode: Int {
    case off = 0
    case heat = 1
    case cool = 2
    case auto = 3
}

enum SecurityMode: Int {
    case stay = 0
    case away = 1
    case night = 2
}

// MARK: - Result types

enum ActionResult: Equatable {
    case success
    case partial(succeeded: Int, failed: Int)
    case error(ActionError)
}

enum ActionError: Error, Equatable {
    case targetNotFound(String)
    case ambiguousTarget([String])
    case unsupportedAction(String)
    case bridgeUnavailable
    case executionFailed(String)
}

// MARK: - ActionEngine

class ActionEngine {

    weak var bridge: Mac2iOS?
    private(set) var menuData: MenuData?
    var onCharacteristicWrite: ((UUID, Any) -> Void)?

    init(bridge: Mac2iOS? = nil) {
        self.bridge = bridge
    }

    // MARK: - Public API

    func updateMenuData(_ data: MenuData) {
        self.menuData = data
    }

    func execute(target: String, action: Action) -> ActionResult {
        guard let bridge = bridge else {
            return .error(.bridgeUnavailable)
        }
        guard let data = menuData else {
            return .error(.bridgeUnavailable)
        }

        let resolved = DeviceResolver.resolve(target, in: data, groups: PreferencesManager.shared.allGroups(in: data))

        switch resolved {
        case .services(let services):
            // Name-based virtual routing, and its collision behaviour:
            // a virtual sensor, once paired, returns through HomeKit under HK's
            // own id, so we recognise it by NAME (see virtualDevice(in:)). A
            // virtual sensor whose name matches a resolved service therefore
            // short-circuits to the store (HAP) BEFORE HomeKit control runs.
            // Consequence: if a real accessory shares a name with a virtual
            // sensor, control routes to the virtual one - so virtual-device names
            // should be kept unique from real accessories. Services with no
            // virtual match fall through to normal HomeKit control below.
            if let vdev = virtualDevice(in: services) {
                return applyVirtual(vdev, action: action)
            }
            return executeOnServices(services, action: action, bridge: bridge)
        case .scene(let scene):
            return executeScene(scene, bridge: bridge)
        case .notFound(let query):
            // Resolver matched no real device: fall back to a virtual match by
            // name. Real devices keep precedence - we only reach here when none
            // matched, so this path cannot shadow a real accessory.
            if let vdev = VirtualDeviceStore.shared.device(named: query) {
                return applyVirtual(vdev, action: action)
            }
            return .error(.targetNotFound(query))
        case .ambiguous(let options):
            return .error(.ambiguousTarget(options.map(\.name)))
        }
    }

    // MARK: - Virtual devices

    /// A resolved service is a virtual device when its name matches one in the
    /// VirtualDeviceStore. (Once paired, the device comes back through HomeKit
    /// with HomeKit's own id, so we match on name rather than identifier.)
    private func virtualDevice(in services: [ServiceData]) -> VirtualDevice? {
        for s in services {
            if let dev = VirtualDeviceStore.shared.device(named: s.name)
                ?? VirtualDeviceStore.shared.device(named: s.accessoryName) {
                return dev
            }
        }
        return nil
    }

    /// Apply a control verb to a read-only virtual sensor: update the store and
    /// push the new state to HAP. Apple Home then notifies every HomeKit client
    /// (including ItsyHome itself), so the menu and SSE update via that round-trip.
    private func applyVirtual(_ device: VirtualDevice, action: Action) -> ActionResult {
        let newState: Bool
        if case .toggle = action {
            newState = VirtualControl.nextState(forToggleFrom: device.state)
        } else if let b = VirtualControl.boolean(for: action) {
            newState = b
        } else {
            return .error(.executionFailed("\(device.name) is a read-only sensor"))
        }
        VirtualControl.setState(device, on: newState)
        return .success
    }

    func executeMultiple(targets: [String], action: Action) -> ActionResult {
        guard bridge != nil else {
            return .error(.bridgeUnavailable)
        }
        guard menuData != nil else {
            return .error(.bridgeUnavailable)
        }

        var succeeded = 0
        var failed = 0

        for target in targets {
            let result = execute(target: target, action: action)
            switch result {
            case .success:
                succeeded += 1
            case .partial(let s, let f):
                succeeded += s
                failed += f
            case .error:
                failed += 1
            }
        }

        if failed == 0 {
            return .success
        } else if succeeded == 0 {
            return .error(.executionFailed("All targets failed"))
        } else {
            return .partial(succeeded: succeeded, failed: failed)
        }
    }

    // MARK: - Execution helpers

    private func executeOnServices(_ services: [ServiceData], action: Action, bridge: Mac2iOS) -> ActionResult {
        var succeeded = 0
        var failed = 0

        for service in services {
            if executeAction(action, on: service, bridge: bridge) {
                succeeded += 1
            } else {
                failed += 1
            }
        }

        if failed == 0 {
            return .success
        } else if succeeded == 0 {
            return .error(.executionFailed("Action not supported on any service"))
        } else {
            return .partial(succeeded: succeeded, failed: failed)
        }
    }

    private func executeScene(_ scene: SceneData, bridge: Mac2iOS) -> ActionResult {
        guard let uuid = UUID(uuidString: scene.uniqueIdentifier) else {
            return .error(.executionFailed("Invalid scene UUID"))
        }
        bridge.executeScene(identifier: uuid)
        return .success
    }

    private func executeAction(_ action: Action, on service: ServiceData, bridge: Mac2iOS) -> Bool {
        switch action {
        case .toggle:
            return executeToggle(on: service, bridge: bridge)
        case .turnOn:
            return executePowerState(true, on: service, bridge: bridge)
        case .turnOff:
            return executePowerState(false, on: service, bridge: bridge)
        case .setBrightness(let value):
            return executeBrightness(value, on: service, bridge: bridge)
        case .setColor(let hue, let saturation):
            return executeColor(hue: hue, saturation: saturation, on: service, bridge: bridge)
        case .setColorTemp(let mired):
            return executeColorTemp(mired, on: service, bridge: bridge)
        case .setPosition(let value):
            return executePosition(value, on: service, bridge: bridge)
        case .setSpeed(let value):
            return executeSpeed(value, on: service, bridge: bridge)
        case .setTargetTemp(let temp):
            return executeTargetTemp(temp, on: service, bridge: bridge)
        case .setMode(let mode):
            return executeThermostatMode(mode, on: service, bridge: bridge)
        case .setHeatingThreshold(let temp):
            return executeHeatingThreshold(temp, on: service, bridge: bridge)
        case .setCoolingThreshold(let temp):
            return executeCoolingThreshold(temp, on: service, bridge: bridge)
        case .lock:
            return executeLockState(locked: true, on: service, bridge: bridge)
        case .unlock:
            return executeLockState(locked: false, on: service, bridge: bridge)
        case .arm(let mode):
            return executeSecurityArm(mode, on: service, bridge: bridge)
        case .disarm:
            return executeSecurityDisarm(on: service, bridge: bridge)
        case .executeScene:
            return false // Scenes handled separately
        }
    }

    private func writeCharacteristic(identifier: UUID, value: Any, bridge: Mac2iOS) {
        bridge.writeCharacteristic(identifier: identifier, value: value)
        onCharacteristicWrite?(identifier, value)
    }

    // MARK: - Individual action executors

    private func executeToggle(on service: ServiceData, bridge: Mac2iOS) -> Bool {
        // Power state toggle (lights, switches, outlets)
        if let idString = service.powerStateId, let id = UUID(uuidString: idString) {
            let current = bridge.getCharacteristicValue(identifier: id) as? Bool ?? false
            writeCharacteristic(identifier: id, value: !current, bridge: bridge)
            return true
        }

        // Active toggle (AC, fans)
        if let idString = service.activeId, let id = UUID(uuidString: idString) {
            let current = bridge.getCharacteristicValue(identifier: id) as? Int ?? 0
            writeCharacteristic(identifier: id, value: current == 0 ? 1 : 0, bridge: bridge)
            return true
        }

        // Lock toggle
        if let idString = service.lockTargetStateId, let id = UUID(uuidString: idString) {
            let current = bridge.getCharacteristicValue(identifier: id) as? Int ?? 1
            writeCharacteristic(identifier: id, value: current == 0 ? 1 : 0, bridge: bridge)
            return true
        }

        // Blind toggle (open/close)
        if let idString = service.targetPositionId, let id = UUID(uuidString: idString) {
            let current = bridge.getCharacteristicValue(identifier: id) as? Int ?? 0
            writeCharacteristic(identifier: id, value: current > 50 ? 0 : 100, bridge: bridge)
            return true
        }

        // Garage door toggle
        if let idString = service.targetDoorStateId, let id = UUID(uuidString: idString) {
            let current = bridge.getCharacteristicValue(identifier: id) as? Int ?? 1
            writeCharacteristic(identifier: id, value: current == 0 ? 1 : 0, bridge: bridge)
            return true
        }

        // Thermostat toggle (off/auto)
        if let idString = service.targetHeatingCoolingStateId, let id = UUID(uuidString: idString) {
            let current = bridge.getCharacteristicValue(identifier: id) as? Int ?? 0
            writeCharacteristic(identifier: id, value: current == 0 ? 3 : 0, bridge: bridge)
            return true
        }

        // Brightness toggle for dimmable lights without power state
        if let idString = service.brightnessId, let id = UUID(uuidString: idString) {
            let current = bridge.getCharacteristicValue(identifier: id) as? Int ?? 0
            writeCharacteristic(identifier: id, value: current > 0 ? 0 : 100, bridge: bridge)
            return true
        }

        // Security system toggle (disarmed/stay armed)
        if let idString = service.securitySystemTargetStateId, let id = UUID(uuidString: idString) {
            let current = bridge.getCharacteristicValue(identifier: id) as? Int ?? 3
            writeCharacteristic(identifier: id, value: current == 3 ? 0 : 3, bridge: bridge)
            return true
        }

        return false
    }

    private func executePowerState(_ on: Bool, on service: ServiceData, bridge: Mac2iOS) -> Bool {
        if let idString = service.powerStateId, let id = UUID(uuidString: idString) {
            writeCharacteristic(identifier: id, value: on, bridge: bridge)
            return true
        }

        if let idString = service.activeId, let id = UUID(uuidString: idString) {
            writeCharacteristic(identifier: id, value: on ? 1 : 0, bridge: bridge)
            return true
        }

        // Thermostats (HomeKit and HA-bridged) don't expose a discrete power
        // characteristic — they use TargetHeatingCoolingState (0=off, 1=heat,
        // 2=cool, 3=auto). Mirror the toggle path: on → auto, off → off.
        // The Temperature submenu still lets the user pick heat/cool/auto
        // explicitly afterwards.
        if let idString = service.targetHeatingCoolingStateId, let id = UUID(uuidString: idString) {
            writeCharacteristic(identifier: id, value: on ? 3 : 0, bridge: bridge)
            return true
        }

        return false
    }

    private func executeBrightness(_ value: Int, on service: ServiceData, bridge: Mac2iOS) -> Bool {
        guard let idString = service.brightnessId, let id = UUID(uuidString: idString) else {
            return false
        }
        let clampedValue = max(0, min(100, value))

        // Explicitly set power state to ensure light turns on/off with brightness
        // HomeKit spec leaves this behavior to the accessory, so we be explicit
        if let powerIdString = service.powerStateId, let powerId = UUID(uuidString: powerIdString) {
            writeCharacteristic(identifier: powerId, value: clampedValue > 0, bridge: bridge)
        }

        writeCharacteristic(identifier: id, value: clampedValue, bridge: bridge)
        return true
    }

    private func executeColor(hue: Double, saturation: Double, on service: ServiceData, bridge: Mac2iOS) -> Bool {
        guard let hueIdString = service.hueId, let hueId = UUID(uuidString: hueIdString),
              let satIdString = service.saturationId, let satId = UUID(uuidString: satIdString) else {
            return false
        }
        let clampedHue = max(0, min(360, hue))
        let clampedSat = max(0, min(100, saturation))
        ColorWriteSequence.run(
            writeSaturation: { writeCharacteristic(identifier: satId, value: clampedSat, bridge: bridge) },
            writeHue: { [weak self] in self?.writeCharacteristic(identifier: hueId, value: clampedHue, bridge: bridge) }
        )
        return true
    }

    private func executeColorTemp(_ mired: Int, on service: ServiceData, bridge: Mac2iOS) -> Bool {
        guard let idString = service.colorTemperatureId, let id = UUID(uuidString: idString) else {
            return false
        }
        var value = mired
        if let minMired = service.colorTemperatureMin {
            value = max(Int(minMired), value)
        }
        if let maxMired = service.colorTemperatureMax {
            value = min(Int(maxMired), value)
        }
        writeCharacteristic(identifier: id, value: value, bridge: bridge)
        return true
    }

    private func executePosition(_ value: Int, on service: ServiceData, bridge: Mac2iOS) -> Bool {
        guard let idString = service.targetPositionId, let id = UUID(uuidString: idString) else {
            return false
        }
        let clampedValue = max(0, min(100, value))
        writeCharacteristic(identifier: id, value: clampedValue, bridge: bridge)
        return true
    }

    private func executeSpeed(_ value: Int, on service: ServiceData, bridge: Mac2iOS) -> Bool {
        guard let idString = service.rotationSpeedId, let id = UUID(uuidString: idString) else {
            return false
        }
        var clampedValue = max(0, min(100, value))
        if let minSpeed = service.rotationSpeedMin {
            clampedValue = max(Int(minSpeed), clampedValue)
        }
        if let maxSpeed = service.rotationSpeedMax {
            clampedValue = min(Int(maxSpeed), clampedValue)
        }
        bridge.writeCharacteristic(identifier: id, value: clampedValue)
        return true
    }

    private func executeTargetTemp(_ temp: Double, on service: ServiceData, bridge: Mac2iOS) -> Bool {
        // Standard thermostat with a single target temperature characteristic.
        if let idString = service.targetTemperatureId, let id = UUID(uuidString: idString) {
            writeCharacteristic(identifier: id, value: temp, bridge: bridge)
            return true
        }

        // Auto-mode thermostats (e.g. Ecobee) and HeaterCooler ACs expose
        // separate heating/cooling thresholds. Writing both to the same
        // value clobbered the auto-mode band (Ecobee enforces a 1°C minimum
        // spread and silently rejected one of the writes). Interpret /temp
        // as "set the upper comfort bound" – the cooling threshold – and
        // leave the heating threshold alone. Clients that need finer control
        // can use the explicit /heat and /cool endpoints.
        if let idString = service.coolingThresholdTemperatureId, let id = UUID(uuidString: idString) {
            writeCharacteristic(identifier: id, value: temp, bridge: bridge)
            return true
        }
        if let idString = service.heatingThresholdTemperatureId, let id = UUID(uuidString: idString) {
            writeCharacteristic(identifier: id, value: temp, bridge: bridge)
            return true
        }

        return false
    }

    private func executeHeatingThreshold(_ temp: Double, on service: ServiceData, bridge: Mac2iOS) -> Bool {
        guard let idString = service.heatingThresholdTemperatureId,
              let id = UUID(uuidString: idString) else { return false }
        writeCharacteristic(identifier: id, value: temp, bridge: bridge)
        return true
    }

    private func executeCoolingThreshold(_ temp: Double, on service: ServiceData, bridge: Mac2iOS) -> Bool {
        guard let idString = service.coolingThresholdTemperatureId,
              let id = UUID(uuidString: idString) else { return false }
        writeCharacteristic(identifier: id, value: temp, bridge: bridge)
        return true
    }

    private func executeThermostatMode(_ mode: String, on service: ServiceData, bridge: Mac2iOS) -> Bool {
        // Three flavours of climate device, each with its own quirks (mirrors
        // the menubar's ThermostatMenuItem / ACMenuItem / HAClimateMenuItem
        // implementations):
        //
        //   • HA climate – `availableHVACModes` lists the supported strings.
        //     Standard HK names are encoded as ints (0/1/2/3); HA-specific
        //     names (auto, dry, fan_only, …) are written as strings so the
        //     HA platform's writeClimateValue routes them correctly.
        //   • HK Thermostat – `validTargetHeatingCoolingStates` is a subset
        //     of [0,1,2,3]. Write the matching Int; reject unsupported.
        //   • HK HeaterCooler (AC) – `validTargetHeaterCoolerStates` is a
        //     subset of [0,1,2] (0=auto, 1=heat, 2=cool). Power lives on
        //     the separate `active` characteristic, so "off" flips Active
        //     and active modes flip Active on plus write the target state.

        // HA climate
        if let availableModes = service.availableHVACModes, !availableModes.isEmpty {
            guard availableModes.contains(mode) else { return false }
            guard let idString = service.targetHeatingCoolingStateId,
                  let id = UUID(uuidString: idString) else { return false }
            switch mode {
            case "off":       writeCharacteristic(identifier: id, value: 0, bridge: bridge)
            case "heat":      writeCharacteristic(identifier: id, value: 1, bridge: bridge)
            case "cool":      writeCharacteristic(identifier: id, value: 2, bridge: bridge)
            case "heat_cool": writeCharacteristic(identifier: id, value: 3, bridge: bridge)
            default:          writeCharacteristic(identifier: id, value: mode, bridge: bridge)
            }
            return true
        }

        // HK Thermostat
        if let idString = service.targetHeatingCoolingStateId, let id = UUID(uuidString: idString) {
            let intFor: [String: Int] = ["off": 0, "heat": 1, "cool": 2, "auto": 3]
            guard let value = intFor[mode] else { return false }
            if let valid = service.validTargetHeatingCoolingStates, !valid.contains(value) {
                return false
            }
            writeCharacteristic(identifier: id, value: value, bridge: bridge)
            return true
        }

        // HK HeaterCooler (AC)
        if let idString = service.targetHeaterCoolerStateId, let id = UUID(uuidString: idString) {
            if mode == "off" {
                guard let activeIdStr = service.activeId,
                      let activeId = UUID(uuidString: activeIdStr) else { return false }
                writeCharacteristic(identifier: activeId, value: 0, bridge: bridge)
                return true
            }
            let intFor: [String: Int] = ["auto": 0, "heat": 1, "cool": 2]
            guard let value = intFor[mode] else { return false }
            if let valid = service.validTargetHeaterCoolerStates, !valid.contains(value) {
                return false
            }
            // Power on first so the mode change actually takes effect.
            if let activeIdStr = service.activeId, let activeId = UUID(uuidString: activeIdStr) {
                writeCharacteristic(identifier: activeId, value: 1, bridge: bridge)
            }
            writeCharacteristic(identifier: id, value: value, bridge: bridge)
            return true
        }

        return false
    }

    private func executeLockState(locked: Bool, on service: ServiceData, bridge: Mac2iOS) -> Bool {
        guard let idString = service.lockTargetStateId, let id = UUID(uuidString: idString) else {
            return false
        }
        // 0 = unsecured (unlocked), 1 = secured (locked)
        writeCharacteristic(identifier: id, value: locked ? 1 : 0, bridge: bridge)
        return true
    }

    private func executeSecurityArm(_ mode: SecurityMode, on service: ServiceData, bridge: Mac2iOS) -> Bool {
        guard let idString = service.securitySystemTargetStateId, let id = UUID(uuidString: idString) else {
            return false
        }
        writeCharacteristic(identifier: id, value: mode.rawValue, bridge: bridge)
        return true
    }

    private func executeSecurityDisarm(on service: ServiceData, bridge: Mac2iOS) -> Bool {
        guard let idString = service.securitySystemTargetStateId, let id = UUID(uuidString: idString) else {
            return false
        }
        // 3 = disarmed
        writeCharacteristic(identifier: id, value: 3, bridge: bridge)
        return true
    }
}
