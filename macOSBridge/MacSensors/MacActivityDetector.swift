//
//  MacActivityDetector.swift
//  macOSBridge
//
//  Tracks whether the Mac is in use (unlocked, display on, recent HID input)
//  without Input Monitoring or Accessibility permissions. Uses a battery-smart
//  one-shot timer that stops completely while locked, display asleep, or sleeping.
//

import AppKit
import CoreGraphics
import Foundation
import IOKit

@MainActor
final class MacActivityDetector {

    struct Reading: Equatable {
        let locked: Bool
        let displayAsleep: Bool
        let idleSeconds: TimeInterval
    }

    var onReadingChanged: ((Reading) -> Void)?

    private var isRunning = false
    private var isPausedForSleep = false
    private var isLocked = false
    private var isDisplayAsleep = false
    private var idleThresholdSeconds: TimeInterval = 300
    private var idleTimer: Timer?

    func start(idleThresholdSeconds: TimeInterval) {
        self.idleThresholdSeconds = max(1, idleThresholdSeconds)
        guard !isRunning else {
            evaluateAndSchedule()
            return
        }
        isRunning = true
        isPausedForSleep = false
        isLocked = Self.querySessionLocked()
        isDisplayAsleep = false

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(handleScreensDidSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(handleScreensDidWake), name: NSWorkspace.screensDidWakeNotification, object: nil)

        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(handleScreenLocked), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(handleScreenUnlocked), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)

        evaluateAndSchedule()
    }

    func updateIdleThreshold(seconds: TimeInterval) {
        idleThresholdSeconds = max(1, seconds)
        guard isRunning, !isPausedForSleep else { return }
        evaluateAndSchedule()
    }

    func pauseForSleep() {
        isPausedForSleep = true
        cancelTimer()
    }

    func resumeAfterWake() {
        isPausedForSleep = false
        guard isRunning else { return }
        isLocked = Self.querySessionLocked()
        isDisplayAsleep = false
        evaluateAndSchedule()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        isPausedForSleep = false
        cancelTimer()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
    }

    func currentReading() -> Reading {
        Reading(
            locked: isLocked,
            displayAsleep: isDisplayAsleep,
            idleSeconds: Self.queryHIDIdleSeconds()
        )
    }

    // MARK: - Notifications

    @objc private func handleScreensDidSleep() {
        isDisplayAsleep = true
        cancelTimer()
        emitReading()
    }

    @objc private func handleScreensDidWake() {
        isDisplayAsleep = false
        isLocked = Self.querySessionLocked()
        guard !isPausedForSleep else { return }
        evaluateAndSchedule()
    }

    @objc private func handleScreenLocked() {
        isLocked = true
        cancelTimer()
        emitReading()
    }

    @objc private func handleScreenUnlocked() {
        isLocked = false
        isDisplayAsleep = false
        guard !isPausedForSleep else { return }
        evaluateAndSchedule()
    }

    // MARK: - Battery-smart timer

    private func evaluateAndSchedule() {
        cancelTimer()
        guard isRunning, !isPausedForSleep else { return }

        let idle = Self.queryHIDIdleSeconds()
        onReadingChanged?(Reading(locked: isLocked, displayAsleep: isDisplayAsleep, idleSeconds: idle))

        // No continuous polling while locked or display asleep.
        guard !isLocked, !isDisplayAsleep else { return }

        // If user is currently active, sleep the timer until the idle threshold could actually be crossed.
        // Once idle, check every 5 s so returning to keyboard/mouse flips Active back on promptly.
        let delay: TimeInterval
        if idle < idleThresholdSeconds {
            delay = max(2.0, min(idleThresholdSeconds - idle + 0.5, 60.0))
        } else {
            delay = 5.0
        }

        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateAndSchedule()
            }
        }
        timer.tolerance = min(1.0, delay * 0.1)
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
    }

    private func emitReading() {
        onReadingChanged?(currentReading())
    }

    private func cancelTimer() {
        idleTimer?.invalidate()
        idleTimer = nil
    }

    // MARK: - System queries (zero TCC permissions required)

    static func queryHIDIdleSeconds() -> TimeInterval {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        if service != 0 {
            defer { IOObjectRelease(service) }
            if let prop = IORegistryEntryCreateCFProperty(
                service, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? NSNumber {
                return Double(prop.uint64Value) / 1_000_000_000.0
            }
        }
        // Fallback to CGEventSource if IOHIDSystem is unavailable.
        let mouse = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved)
        let key = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        let click = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
        let scroll = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .scrollWheel)
        return min(mouse, key, click, scroll)
    }

    private static func querySessionLocked() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (dict["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }
}
