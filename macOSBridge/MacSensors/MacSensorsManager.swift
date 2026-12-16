//
//  MacSensorsManager.swift
//  macOSBridge
//
//  Coordinates Mac sensor detection, debouncing, sleep/wake lifecycle, HomeKit
//  bridge publishing, and Home Assistant mobile_app publishing.
//  When every sensor is off (the default), zero detectors, listeners, or timers run.
//

import Foundation
import os.log

@MainActor
final class MacSensorsManager {

    static let shared = MacSensorsManager()

    static let stateChangedNotification = Notification.Name("macSensorsStateChanged")

    private let logger = Logger(subsystem: "com.nickustinov.itsyhome.macOSBridge", category: "MacSensors")

    private let audioDetector = MacAudioInputDetector()
    private let cameraDetector = MacCameraDetector()
    private let activityDetector = MacActivityDetector()
    let haPublisher = HAMacSensorPublisher()

    private var stateMachine = MacSensorStateMachine(debounceInterval: 2.0)
    private var debounceTimer: Timer?
    private var activeSensors: Set<MacSensorKind> = []
    private var lastCapturingProcesses: [AudioInputProcessInfo] = []
    private var isTalkingInItsyhome = false
    private var isStarted = false

    private init() {
        audioDetector.onProcessesChanged = { [weak self] processes in
            Task { @MainActor [weak self] in
                self?.handleAudioProcessesChanged(processes)
            }
        }
        cameraDetector.onCameraUsageChanged = { [weak self] active in
            Task { @MainActor [weak self] in
                self?.handleCameraChanged(active)
            }
        }
        activityDetector.onReadingChanged = { [weak self] reading in
            Task { @MainActor [weak self] in
                self?.handleActivityReading(reading)
            }
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTalkBackDidChange(_:)),
            name: .cameraTalkBackDidChange,
            object: nil
        )
    }

    // MARK: - Public state

    var snapshot: MacSensorSnapshot { stateMachine.published }

    /// True whenever Pro is active and at least one Mac sensor is enabled.
    var isSharing: Bool {
        ProStatusCache.shared.isPro && PreferencesManager.shared.anyMacSensorEnabled
    }

    var haStatus: HAMacSensorPublisher.Status { haPublisher.status }

    // MARK: - Lifecycle

    /// Re-reads preferences and Pro status, starting or stopping individual
    /// detectors as needed. Safe to call repeatedly.
    func refreshConfiguration() {
        let isPro = ProStatusCache.shared.isPro
        let desired: Set<MacSensorKind> = isPro ? PreferencesManager.shared.enabledMacSensors : []
        let idleSeconds = TimeInterval(PreferencesManager.shared.macSensorIdleMinutes * 60)

        let previous = activeSensors
        let disabledJustNow = previous.subtracting(desired)
        let enabledJustNow = desired.subtracting(previous)
        activeSensors = desired

        // Stop detectors for turned-off sensors immediately.
        for kind in disabledJustNow {
            stopDetector(for: kind)
            stateMachine.resetSensor(kind)
        }

        // Update idle threshold & exclusion filtering.
        stateMachine.setIdleThreshold(seconds: idleSeconds)
        if desired.contains(.active) {
            activityDetector.updateIdleThreshold(seconds: idleSeconds)
        }

        // Start detectors for newly enabled sensors and seed initial readings.
        for kind in enabledJustNow {
            startDetector(for: kind, idleSeconds: idleSeconds)
        }

        // Re-evaluate mic exclusions if mic is already running.
        if desired.contains(.microphone) && !enabledJustNow.contains(.microphone) {
            reevaluateMicrophone(immediate: false)
        }

        if desired.isEmpty {
            cancelDebounceTimer()
            isStarted = false
        } else {
            isStarted = true
        }

        publishConfigurationChange(enabled: desired, disabledJustNow: disabledJustNow)
        postStateChanged()
    }

    /// The switch on Settings → Sensors. The menu bar indicator turns it off
    /// with one click (Guideline 2.5.14). Off, the HomeKit bridge stops with
    /// its sensors in place, so Apple Home keeps their rooms and automations.
    func setSharing(_ isOn: Bool) {
        PreferencesManager.shared.sensorSharingEnabled = isOn
        refreshConfiguration()
        let bridge = VirtualBridgeService.shared
        if isOn {
            bridge.startIfEnabled()
        } else {
            Task {
                await bridge.stop()
                bridge.startIfEnabled() // if it was turned on again meanwhile
            }
        }
    }

    /// Called on `NSWorkspace.willSleepNotification`. Immediately flushes all
    /// sensors to `false` and pauses every detector so dark wakes do zero work.
    func handleSystemWillSleep() {
        guard !activeSensors.isEmpty else { return }
        cancelDebounceTimer()
        let changed = stateMachine.systemWillSleep()
        pauseDetectorsForSleep()

        let snapshot = stateMachine.published
        let enabled = activeSensors

        if PlatformManager.shared.selectedPlatform == .homeKit {
            for kind in changed where enabled.contains(kind) {
                Task { await VirtualBridgeService.shared.setMacSensorState(kind, on: false) }
            }
        } else if PlatformManager.shared.selectedPlatform == .homeAssistant {
            Task { await haPublisher.flushAllOff(enabled: enabled, snapshot: snapshot) }
        }
        postStateChanged()
    }

    /// Called on full wake (`NSWorkspace.didWakeNotification`). Resumes enabled
    /// detectors and reports live states again.
    func handleSystemDidWake() {
        guard !activeSensors.isEmpty else { return }
        let idleSeconds = TimeInterval(PreferencesManager.shared.macSensorIdleMinutes * 60)
        resumeDetectorsAfterWake(idleSeconds: idleSeconds)

        let micActive = activeSensors.contains(.microphone) ? queryFilteredMicActive() : false
        let camActive = activeSensors.contains(.camera) ? cameraDetector.isAnyCameraInUse() : false
        let reading = activeSensors.contains(.active)
            ? activityDetector.currentReading()
            : MacActivityDetector.Reading(locked: false, displayAsleep: false, idleSeconds: 0)

        let changed = stateMachine.systemDidWake(
            microphone: micActive,
            camera: camActive,
            locked: reading.locked,
            displayAsleep: reading.displayAsleep,
            idleSeconds: reading.idleSeconds
        )
        publishStateChanges(changed)
        postStateChanged()
    }

    /// Called on app quit – best-effort flush all sensors to off.
    func handleAppWillTerminate() {
        guard !activeSensors.isEmpty else { return }
        cancelDebounceTimer()
        _ = stateMachine.systemWillSleep()
        if PlatformManager.shared.selectedPlatform == .homeAssistant {
            let enabled = activeSensors
            let snap = stateMachine.published
            Task { await haPublisher.flushAllOff(enabled: enabled, snapshot: snap) }
        }
    }

    /// Retry Home Assistant registration/publish (e.g. after HA reconnects or user clicks Retry).
    func retryHomeAssistantSync() {
        guard PlatformManager.shared.selectedPlatform == .homeAssistant, !activeSensors.isEmpty else { return }
        let enabled = activeSensors
        let snap = stateMachine.published
        Task { await haPublisher.syncAndPublish(enabled: enabled, snapshot: snap) }
    }

    // MARK: - Detector lifecycle

    private func startDetector(for kind: MacSensorKind, idleSeconds: TimeInterval) {
        switch kind {
        case .microphone:
            guard kind.isSupportedOnCurrentOS else { return }
            audioDetector.start()
            let processes = audioDetector.currentCapturingProcesses()
            lastCapturingProcesses = processes
            let micActive = hasNonExcludedMicCapture(in: processes)
            _ = stateMachine.syncImmediate(microphone: micActive)
        case .camera:
            cameraDetector.start()
            let camActive = cameraDetector.isAnyCameraInUse()
            _ = stateMachine.syncImmediate(camera: camActive)
        case .active:
            activityDetector.start(idleThresholdSeconds: idleSeconds)
            let reading = activityDetector.currentReading()
            _ = stateMachine.syncImmediate(
                locked: reading.locked,
                displayAsleep: reading.displayAsleep,
                idleSeconds: reading.idleSeconds
            )
        }
    }

    private func stopDetector(for kind: MacSensorKind) {
        switch kind {
        case .microphone:
            audioDetector.stop()
            lastCapturingProcesses = []
        case .camera:
            cameraDetector.stop()
        case .active:
            activityDetector.stop()
        }
    }

    private func pauseDetectorsForSleep() {
        if activeSensors.contains(.microphone) { audioDetector.stop() }
        if activeSensors.contains(.camera) { cameraDetector.stop() }
        if activeSensors.contains(.active) { activityDetector.pauseForSleep() }
    }

    private func resumeDetectorsAfterWake(idleSeconds: TimeInterval) {
        if activeSensors.contains(.microphone) { audioDetector.start() }
        if activeSensors.contains(.camera) { cameraDetector.start() }
        if activeSensors.contains(.active) {
            activityDetector.updateIdleThreshold(seconds: idleSeconds)
            activityDetector.resumeAfterWake()
        }
    }

    // MARK: - Detector callbacks

    private func handleAudioProcessesChanged(_ processes: [AudioInputProcessInfo]) {
        guard activeSensors.contains(.microphone) else { return }
        lastCapturingProcesses = processes
        reevaluateMicrophone(immediate: false)
    }

    private func reevaluateMicrophone(immediate: Bool) {
        let active = hasNonExcludedMicCapture(in: lastCapturingProcesses)
        if immediate {
            let changed = stateMachine.syncImmediate(microphone: active)
            if !changed.isEmpty {
                publishStateChanges(changed)
                postStateChanged()
            }
        } else {
            let changed = stateMachine.setRawMicrophone(active, now: ProcessInfo.processInfo.systemUptime)
            if !changed.isEmpty {
                publishStateChanges(changed)
                postStateChanged()
            }
            scheduleDebounceTimerIfNeeded()
        }
    }

    private func handleCameraChanged(_ active: Bool) {
        guard activeSensors.contains(.camera) else { return }
        let changed = stateMachine.setRawCamera(active, now: ProcessInfo.processInfo.systemUptime)
        if !changed.isEmpty {
            publishStateChanges(changed)
            postStateChanged()
        }
        scheduleDebounceTimerIfNeeded()
    }

    private func handleActivityReading(_ reading: MacActivityDetector.Reading) {
        guard activeSensors.contains(.active) else { return }
        let changed = stateMachine.setActivity(
            locked: reading.locked,
            displayAsleep: reading.displayAsleep,
            idleSeconds: reading.idleSeconds
        )
        if !changed.isEmpty {
            publishStateChanges(changed)
            postStateChanged()
        }
    }

    @objc private func handleTalkBackDidChange(_ notification: Notification) {
        let talking = (notification.userInfo?["isTalking"] as? Bool) ?? false
        guard talking != isTalkingInItsyhome else { return }
        isTalkingInItsyhome = talking
        if activeSensors.contains(.microphone) {
            reevaluateMicrophone(immediate: false)
        }
    }

    // MARK: - Debounce timer

    private func scheduleDebounceTimerIfNeeded() {
        cancelDebounceTimer()
        guard let deadline = stateMachine.nextDebounceDeadline() else { return }
        let delay = max(0.05, deadline - ProcessInfo.processInfo.systemUptime)
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.fireDebounceTick()
            }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        debounceTimer = timer
    }

    private func fireDebounceTick() {
        debounceTimer = nil
        let changed = stateMachine.tick(now: ProcessInfo.processInfo.systemUptime)
        if !changed.isEmpty {
            publishStateChanges(changed)
            postStateChanged()
        }
        scheduleDebounceTimerIfNeeded()
    }

    private func cancelDebounceTimer() {
        debounceTimer?.invalidate()
        debounceTimer = nil
    }

    // MARK: - Filtering

    private func queryFilteredMicActive() -> Bool {
        let processes = audioDetector.currentCapturingProcesses()
        lastCapturingProcesses = processes
        return hasNonExcludedMicCapture(in: processes)
    }

    private func hasNonExcludedMicCapture(in processes: [AudioInputProcessInfo]) -> Bool {
        let exclusions = PreferencesManager.shared.macSensorExcludedApps
        return processes.contains { process in
            !MacSensorExclusionMatcher.isExcluded(
                process,
                userExclusions: exclusions,
                isTalkingInItsyhome: isTalkingInItsyhome
            )
        }
    }

    // MARK: - Publishing

    private func publishConfigurationChange(enabled: Set<MacSensorKind>, disabledJustNow: Set<MacSensorKind>) {
        let snap = stateMachine.published
        switch PlatformManager.shared.selectedPlatform {
        case .homeKit:
            Task {
                await VirtualBridgeService.shared.syncMacSensors(enabled: enabled, states: snap)
            }
        case .homeAssistant:
            Task {
                await haPublisher.syncAndPublish(
                    enabled: enabled,
                    disabledJustNow: disabledJustNow,
                    snapshot: snap
                )
            }
        case .none:
            break
        }
    }

    private func publishStateChanges(_ changed: Set<MacSensorKind>) {
        let relevant = changed.intersection(activeSensors)
        guard !relevant.isEmpty else { return }
        let snap = stateMachine.published

        switch PlatformManager.shared.selectedPlatform {
        case .homeKit:
            for kind in relevant {
                Task { await VirtualBridgeService.shared.setMacSensorState(kind, on: snap[kind]) }
            }
        case .homeAssistant:
            let enabled = activeSensors
            Task { await haPublisher.publishUpdate(kinds: relevant, enabled: enabled, snapshot: snap) }
        case .none:
            break
        }
    }

    private func postStateChanged() {
        NotificationCenter.default.post(name: Self.stateChangedNotification, object: nil)
    }
}
