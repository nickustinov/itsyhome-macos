//
//  MacSensorStateMachine.swift
//  macOSBridge
//
//  Pure deterministic state machine for Mac sensors:
//  - Debounces microphone and camera flickers (< 2s)
//  - Flips Mac in use off immediately on lock or display sleep
//  - Flushes all sensors off immediately before system sleep
//  - Emits nothing while system is asleep (including dark wakes)
//

import Foundation

struct MacActiveAttributes: Equatable {
    var locked: Bool
    var displayAsleep: Bool
    var sleeping: Bool
    var idle: Bool
    var idleSeconds: Int

    var dictionary: [String: Any] {
        [
            "locked": locked,
            "display_asleep": displayAsleep,
            "sleeping": sleeping,
            "idle": idle,
            "idle_seconds": idleSeconds
        ]
    }
}

struct MacSensorSnapshot: Equatable {
    var microphone: Bool = false
    var camera: Bool = false
    var active: Bool = false
    var activeAttributes = MacActiveAttributes(
        locked: false,
        displayAsleep: false,
        sleeping: false,
        idle: false,
        idleSeconds: 0
    )

    subscript(_ kind: MacSensorKind) -> Bool {
        get {
            switch kind {
            case .microphone: return microphone
            case .camera: return camera
            case .active: return active
            }
        }
        set {
            switch kind {
            case .microphone: microphone = newValue
            case .camera: camera = newValue
            case .active: active = newValue
            }
        }
    }
}

/// Pure, clock-driven state machine so every debounce, lock, sleep, and dark-wake
/// edge case can be unit-tested deterministically.
struct MacSensorStateMachine {

    /// Debounce duration for microphone and camera transitions.
    /// 2.0 s filters brief flickers while staying comfortably under the 3 s acceptance bar.
    let debounceInterval: TimeInterval

    private(set) var published = MacSensorSnapshot()
    private(set) var isSystemAsleep = false

    private var pendingValues: [MacSensorKind: (target: Bool, since: TimeInterval)] = [:]
    private var lastRawMic = false
    private var lastRawCamera = false
    private var isLocked = false
    private var isDisplayAsleep = false
    private var idleSeconds: TimeInterval = 0
    private var idleThresholdSeconds: TimeInterval = 300

    init(debounceInterval: TimeInterval = 2.0) {
        self.debounceInterval = debounceInterval
    }

    /// Update idle threshold (e.g. when user changes idle minutes in Settings).
    /// Returns changed sensors if `active` flipped immediately.
    @discardableResult
    mutating func setIdleThreshold(seconds: TimeInterval) -> Set<MacSensorKind> {
        idleThresholdSeconds = max(1, seconds)
        guard !isSystemAsleep else { return [] }
        return recomputeActive()
    }

    /// Update raw microphone capture state at monotonic timestamp `now`.
    /// Returns sensors whose published state changed immediately (usually empty until debounce elapses).
    @discardableResult
    mutating func setRawMicrophone(_ active: Bool, now: TimeInterval) -> Set<MacSensorKind> {
        lastRawMic = active
        guard !isSystemAsleep else { return [] }
        return scheduleDebounced(.microphone, target: active, now: now)
    }

    /// Update raw camera capture state at monotonic timestamp `now`.
    @discardableResult
    mutating func setRawCamera(_ active: Bool, now: TimeInterval) -> Set<MacSensorKind> {
        lastRawCamera = active
        guard !isSystemAsleep else { return [] }
        return scheduleDebounced(.camera, target: active, now: now)
    }

    /// Seed initial state immediately without debounce (e.g. when a sensor is first enabled or after wake).
    @discardableResult
    mutating func syncImmediate(
        microphone: Bool? = nil,
        camera: Bool? = nil,
        locked: Bool? = nil,
        displayAsleep: Bool? = nil,
        idleSeconds: TimeInterval? = nil
    ) -> Set<MacSensorKind> {
        guard !isSystemAsleep else { return [] }
        var changed: Set<MacSensorKind> = []
        if let microphone {
            lastRawMic = microphone
            pendingValues.removeValue(forKey: .microphone)
            if published.microphone != microphone {
                published.microphone = microphone
                changed.insert(.microphone)
            }
        }
        if let camera {
            lastRawCamera = camera
            pendingValues.removeValue(forKey: .camera)
            if published.camera != camera {
                published.camera = camera
                changed.insert(.camera)
            }
        }
        if let locked { isLocked = locked }
        if let displayAsleep { isDisplayAsleep = displayAsleep }
        if let idleSeconds { self.idleSeconds = max(0, idleSeconds) }
        changed.formUnion(recomputeActive())
        return changed
    }

    /// Update lock, display sleep, or idle time. Never debounced – locking or display sleep
    /// turns "Mac in use" off immediately.
    @discardableResult
    mutating func setActivity(locked: Bool? = nil, displayAsleep: Bool? = nil, idleSeconds: TimeInterval? = nil) -> Set<MacSensorKind> {
        if let locked { isLocked = locked }
        if let displayAsleep { isDisplayAsleep = displayAsleep }
        if let idleSeconds { self.idleSeconds = max(0, idleSeconds) }
        guard !isSystemAsleep else { return [] }
        return recomputeActive()
    }

    /// Advance the debounce clock to `now`. Returns sensors whose published state flipped.
    mutating func tick(now: TimeInterval) -> Set<MacSensorKind> {
        guard !isSystemAsleep else { return [] }
        var changed: Set<MacSensorKind> = []
        for (kind, pending) in pendingValues {
            if now - pending.since >= debounceInterval {
                pendingValues.removeValue(forKey: kind)
                if published[kind] != pending.target {
                    published[kind] = pending.target
                    changed.insert(kind)
                }
            }
        }
        return changed
    }

    /// Next timestamp when a pending debounce will fire, or nil if none pending.
    func nextDebounceDeadline() -> TimeInterval? {
        guard !isSystemAsleep else { return nil }
        return pendingValues.values.map { $0.since + debounceInterval }.min()
    }

    /// Called on `NSWorkspace.willSleepNotification`. Immediately sets every sensor to `false`
    /// and enters sleep mode so dark wakes emit nothing.
    mutating func systemWillSleep() -> Set<MacSensorKind> {
        isSystemAsleep = true
        pendingValues.removeAll()
        var changed: Set<MacSensorKind> = []
        if published.microphone { published.microphone = false; changed.insert(.microphone) }
        if published.camera { published.camera = false; changed.insert(.camera) }
        if published.active { published.active = false; changed.insert(.active) }
        published.activeAttributes = MacActiveAttributes(
            locked: isLocked,
            displayAsleep: true,
            sleeping: true,
            idle: true,
            idleSeconds: Int(idleSeconds)
        )
        return changed
    }

    /// Called on full wake (`NSWorkspace.didWakeNotification`). Re-evaluates all sensors
    /// against current live readings immediately.
    mutating func systemDidWake(
        microphone: Bool,
        camera: Bool,
        locked: Bool,
        displayAsleep: Bool,
        idleSeconds: TimeInterval
    ) -> Set<MacSensorKind> {
        isSystemAsleep = false
        pendingValues.removeAll()
        return syncImmediate(
            microphone: microphone,
            camera: camera,
            locked: locked,
            displayAsleep: displayAsleep,
            idleSeconds: idleSeconds
        )
    }

    /// Reset a single sensor to false (e.g. when the user turns it off in Settings).
    mutating func resetSensor(_ kind: MacSensorKind) {
        pendingValues.removeValue(forKey: kind)
        published[kind] = false
        if kind == .microphone { lastRawMic = false }
        if kind == .camera { lastRawCamera = false }
    }

    // MARK: - Private

    private mutating func scheduleDebounced(_ kind: MacSensorKind, target: Bool, now: TimeInterval) -> Set<MacSensorKind> {
        if target == published[kind] {
            // Flickered back to the published value before debounce elapsed – cancel pending flip.
            pendingValues.removeValue(forKey: kind)
            return []
        }
        if debounceInterval <= 0 {
            pendingValues.removeValue(forKey: kind)
            published[kind] = target
            return [kind]
        }
        if let existing = pendingValues[kind], existing.target == target {
            return []
        }
        pendingValues[kind] = (target: target, since: now)
        return []
    }

    private mutating func recomputeActive() -> Set<MacSensorKind> {
        let isIdle = idleSeconds >= idleThresholdSeconds
        let newActive = !isSystemAsleep && !isLocked && !isDisplayAsleep && !isIdle
        let newAttrs = MacActiveAttributes(
            locked: isLocked,
            displayAsleep: isDisplayAsleep,
            sleeping: isSystemAsleep,
            idle: isIdle,
            idleSeconds: Int(idleSeconds)
        )
        let activeChanged = published.active != newActive
        published.active = newActive
        published.activeAttributes = newAttrs
        return activeChanged ? [.active] : []
    }
}
