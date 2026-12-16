//
//  MacSensorsTests.swift
//  macOSBridgeTests
//
//  Unit tests for Mac sensors: state machine (debounce, lock, sleep, dark wake),
//  exclusion matching, OS version gating, Migration Assistant hardware guard,
//  and Home Assistant mobile_app registration/publishing/410 recovery.
//

import XCTest
import HAPCore
import HAPSwift
@testable import macOSBridge

// MARK: - State machine tests

final class MacSensorStateMachineTests: XCTestCase {

    func testBriefMicrophoneFlickerIsDebounced() {
        var sm = MacSensorStateMachine(debounceInterval: 2.0)

        XCTAssertTrue(sm.setRawMicrophone(true, now: 10.0).isEmpty)
        XCTAssertFalse(sm.published.microphone)

        // Flickers off after 1.2 s – before debounce elapses.
        XCTAssertTrue(sm.setRawMicrophone(false, now: 11.2).isEmpty)
        XCTAssertTrue(sm.tick(now: 12.5).isEmpty)
        XCTAssertFalse(sm.published.microphone)
        XCTAssertNil(sm.nextDebounceDeadline())
    }

    func testSustainedMicrophoneAndCameraFlipAfterDebounce() {
        var sm = MacSensorStateMachine(debounceInterval: 2.0)

        _ = sm.setRawMicrophone(true, now: 100.0)
        _ = sm.setRawCamera(true, now: 100.5)

        XCTAssertTrue(sm.tick(now: 101.9).isEmpty)
        XCTAssertEqual(sm.tick(now: 102.0), [.microphone])
        XCTAssertTrue(sm.published.microphone)
        XCTAssertFalse(sm.published.camera)

        XCTAssertEqual(sm.tick(now: 102.5), [.camera])
        XCTAssertTrue(sm.published.camera)

        // Hang up: both turn off after debounce.
        _ = sm.setRawMicrophone(false, now: 200.0)
        _ = sm.setRawCamera(false, now: 200.0)
        XCTAssertEqual(sm.tick(now: 202.0), [.microphone, .camera])
        XCTAssertFalse(sm.published.microphone)
        XCTAssertFalse(sm.published.camera)
    }

    func testLockAndDisplaySleepTurnActiveOffImmediately() {
        var sm = MacSensorStateMachine(debounceInterval: 2.0)
        _ = sm.setIdleThreshold(seconds: 300)
        _ = sm.syncImmediate(locked: false, displayAsleep: false, idleSeconds: 10)
        XCTAssertTrue(sm.published.active)
        XCTAssertFalse(sm.published.activeAttributes.locked)

        // Locking flips Active off immediately without debounce.
        XCTAssertEqual(sm.setActivity(locked: true), [.active])
        XCTAssertFalse(sm.published.active)
        XCTAssertTrue(sm.published.activeAttributes.locked)

        // Unlocking restores Active immediately.
        XCTAssertEqual(sm.setActivity(locked: false, idleSeconds: 1), [.active])
        XCTAssertTrue(sm.published.active)

        // Display sleep flips Active off immediately.
        XCTAssertEqual(sm.setActivity(displayAsleep: true), [.active])
        XCTAssertFalse(sm.published.active)
        XCTAssertTrue(sm.published.activeAttributes.displayAsleep)
    }

    func testIdleThresholdControlsActiveState() {
        var sm = MacSensorStateMachine(debounceInterval: 2.0)
        _ = sm.setIdleThreshold(seconds: 300)
        _ = sm.setActivity(locked: false, displayAsleep: false, idleSeconds: 299)
        XCTAssertTrue(sm.published.active)

        XCTAssertEqual(sm.setActivity(idleSeconds: 300), [.active])
        XCTAssertFalse(sm.published.active)
        XCTAssertTrue(sm.published.activeAttributes.idle)

        // Raising the idle threshold makes the Mac active again immediately.
        XCTAssertEqual(sm.setIdleThreshold(seconds: 600), [.active])
        XCTAssertTrue(sm.published.active)
    }

    func testSleepFlushesAllOffAndDarkWakeEmitsNothing() {
        var sm = MacSensorStateMachine(debounceInterval: 2.0)
        _ = sm.syncImmediate(microphone: true, camera: true, locked: false, displayAsleep: false, idleSeconds: 5)
        XCTAssertTrue(sm.published.microphone)
        XCTAssertTrue(sm.published.camera)
        XCTAssertTrue(sm.published.active)

        let sleepChanged = sm.systemWillSleep()
        XCTAssertEqual(sleepChanged, [.microphone, .camera, .active])
        XCTAssertFalse(sm.published.microphone)
        XCTAssertFalse(sm.published.camera)
        XCTAssertFalse(sm.published.active)
        XCTAssertTrue(sm.published.activeAttributes.sleeping)

        // Events during sleep / dark wake produce zero changes.
        XCTAssertTrue(sm.setRawMicrophone(true, now: 10.0).isEmpty)
        XCTAssertTrue(sm.setRawCamera(true, now: 10.0).isEmpty)
        XCTAssertTrue(sm.setActivity(locked: false, displayAsleep: false, idleSeconds: 0).isEmpty)
        XCTAssertTrue(sm.tick(now: 20.0).isEmpty)
        XCTAssertNil(sm.nextDebounceDeadline())

        // Full wake restores live readings immediately.
        let wakeChanged = sm.systemDidWake(
            microphone: false,
            camera: false,
            locked: false,
            displayAsleep: false,
            idleSeconds: 2
        )
        XCTAssertEqual(wakeChanged, [.active])
        XCTAssertTrue(sm.published.active)
        XCTAssertFalse(sm.published.activeAttributes.sleeping)
    }
}

// MARK: - Exclusions & availability tests

final class MacSensorExclusionTests: XCTestCase {

    func testOwnProcessAndBundleAreAlwaysExcluded() {
        let ownPID = AudioInputProcessInfo(pid: 4242, bundleId: "com.other.app", appName: "Other", inputDeviceNames: [])
        XCTAssertTrue(MacSensorExclusionMatcher.isExcluded(ownPID, userExclusions: [], ownPID: 4242))

        let ownBundle = AudioInputProcessInfo(pid: 999, bundleId: "com.nickustinov.itsyhome", appName: "Itsyhome", inputDeviceNames: [])
        XCTAssertTrue(MacSensorExclusionMatcher.isExcluded(ownBundle, userExclusions: [], ownPID: 1))
    }

    func testDefaultExclusionsMatchAppsAndVirtualAudioDevices() {
        let defaults = MacSensorExclusionMatcher.defaultExclusions

        let krisp = AudioInputProcessInfo(pid: 10, bundleId: "ai.krisp.krispMac", appName: "Krisp", inputDeviceNames: ["MacBook Air Microphone"])
        XCTAssertTrue(MacSensorExclusionMatcher.isExcluded(krisp, userExclusions: defaults, ownPID: 1))

        let dictation = AudioInputProcessInfo(pid: 11, bundleId: "com.apple.corespeechd_system", appName: "", inputDeviceNames: ["MacBook Air Microphone"])
        XCTAssertTrue(MacSensorExclusionMatcher.isExcluded(dictation, userExclusions: defaults, ownPID: 1))

        let blackhole = AudioInputProcessInfo(pid: 12, bundleId: "com.some.daw", appName: "DAW", inputDeviceNames: ["BlackHole 2ch"])
        XCTAssertTrue(MacSensorExclusionMatcher.isExcluded(blackhole, userExclusions: defaults, ownPID: 1))

        let loopback = AudioInputProcessInfo(pid: 13, bundleId: "com.rogueamoeba.Loopback", appName: "Loopback", inputDeviceNames: ["Loopback Audio"])
        XCTAssertTrue(MacSensorExclusionMatcher.isExcluded(loopback, userExclusions: defaults, ownPID: 1))

        let facetime = AudioInputProcessInfo(pid: 14, bundleId: "com.apple.FaceTime", appName: "FaceTime", inputDeviceNames: ["MacBook Air Microphone"])
        XCTAssertFalse(MacSensorExclusionMatcher.isExcluded(facetime, userExclusions: defaults, ownPID: 1))
    }

    func testCameraTalkBackSuppressesHomeKitDaemonsOnly() {
        let avconf = AudioInputProcessInfo(pid: 20, bundleId: "com.apple.avconferenced", appName: "", inputDeviceNames: ["MacBook Air Microphone"])
        XCTAssertFalse(MacSensorExclusionMatcher.isExcluded(avconf, userExclusions: [], ownPID: 1, isTalkingInItsyhome: false))
        XCTAssertTrue(MacSensorExclusionMatcher.isExcluded(avconf, userExclusions: [], ownPID: 1, isTalkingInItsyhome: true))

        // Real call running concurrently still counts.
        let zoom = AudioInputProcessInfo(pid: 21, bundleId: "us.zoom.xos", appName: "zoom.us", inputDeviceNames: ["MacBook Air Microphone"])
        XCTAssertFalse(MacSensorExclusionMatcher.isExcluded(zoom, userExclusions: [], ownPID: 1, isTalkingInItsyhome: true))
    }

    func testMicrophoneRequiresMacOS14_2() {
        let v14_0 = OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0)
        let v14_1 = OperatingSystemVersion(majorVersion: 14, minorVersion: 1, patchVersion: 2)
        let v14_2 = OperatingSystemVersion(majorVersion: 14, minorVersion: 2, patchVersion: 0)
        let v27_2 = OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0)

        XCTAssertFalse(MacSensorKind.isSupported(.microphone, osVersion: v14_0))
        XCTAssertFalse(MacSensorKind.isSupported(.microphone, osVersion: v14_1))
        XCTAssertTrue(MacSensorKind.isSupported(.microphone, osVersion: v14_2))
        XCTAssertTrue(MacSensorKind.isSupported(.microphone, osVersion: v27_2))

        XCTAssertTrue(MacSensorKind.isSupported(.camera, osVersion: v14_0))
        XCTAssertTrue(MacSensorKind.isSupported(.active, osVersion: v14_0))
    }

    func testHardwareMigrationResetLogic() {
        XCTAssertFalse(VirtualBridgeService.shouldResetForHardwareChange(storedHardwareUUID: nil, currentHardwareUUID: "AAA"))
        XCTAssertFalse(VirtualBridgeService.shouldResetForHardwareChange(storedHardwareUUID: "AAA", currentHardwareUUID: "AAA"))
        XCTAssertTrue(VirtualBridgeService.shouldResetForHardwareChange(storedHardwareUUID: "AAA", currentHardwareUUID: "BBB"))
        XCTAssertFalse(VirtualBridgeService.shouldResetForHardwareChange(storedHardwareUUID: "AAA", currentHardwareUUID: nil))
    }
}

// MARK: - Home Assistant mobile_app publisher tests

private final class MockHATransport: HAMacSensorHTTPTransport, @unchecked Sendable {
    struct RecordedRequest {
        let url: URL
        let method: String
        let authHeader: String?
        let jsonBody: [String: Any]?
    }

    private let lock = NSLock()
    var recorded: [RecordedRequest] = []
    var responder: ((URLRequest) throws -> (Data, Int))?

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let json = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        lock.lock()
        recorded.append(RecordedRequest(
            url: request.url!,
            method: request.httpMethod ?? "GET",
            authHeader: request.value(forHTTPHeaderField: "Authorization"),
            jsonBody: json
        ))
        let handler = responder
        lock.unlock()

        let (data, code) = try handler?(request) ?? (Data(), 200)
        let http = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
        return (data, http)
    }
}

private final class InMemoryRegistrationStore: HAMacSensorRegistrationStore {
    var storage: [String: HAMobileAppRegistration] = [:]
    func load(serverKey: String) -> HAMobileAppRegistration? { storage[serverKey] }
    func save(_ registration: HAMobileAppRegistration, serverKey: String) { storage[serverKey] = registration }
    func delete(serverKey: String) { storage.removeValue(forKey: serverKey) }
}

@MainActor
final class HAMacSensorPublisherTests: XCTestCase {

    func testRegistersDeviceAndSensorsWithoutCloudRelay() async {
        let transport = MockHATransport()
        let store = InMemoryRegistrationStore()
        transport.responder = { req in
            if req.url!.path.hasSuffix("/api/mobile_app/registrations") {
                let data = try JSONSerialization.data(withJSONObject: [
                    "webhook_id": "wh_abc123",
                    "cloudhook_url": "https://hooks.nabu.casa/should_never_be_used"
                ])
                return (data, 201)
            }
            return (Data("{}".utf8), 200)
        }

        let publisher = HAMacSensorPublisher(
            transport: transport,
            store: store,
            credentialsProvider: { (URL(string: "https://ha.local:8123/api/websocket")!, "tok_123") },
            deviceIdProvider: { "itsyhome-test-mac" },
            deviceNameProvider: { "MacBook Air (Itsyhome)" }
        )

        var snap = MacSensorSnapshot()
        snap.microphone = true
        snap.active = true
        snap.activeAttributes = MacActiveAttributes(locked: false, displayAsleep: false, sleeping: false, idle: false, idleSeconds: 12)

        await publisher.syncAndPublish(enabled: [.microphone, .active], snapshot: snap)

        XCTAssertEqual(publisher.status, .connected)
        // 1 device registration + 2 sensor registrations + 1 state update
        XCTAssertEqual(transport.recorded.count, 4)

        // Device registration
        let regReq = transport.recorded[0]
        XCTAssertEqual(regReq.url.absoluteString, "https://ha.local:8123/api/mobile_app/registrations")
        XCTAssertEqual(regReq.authHeader, "Bearer tok_123")
        XCTAssertEqual(regReq.jsonBody?["device_name"] as? String, "MacBook Air (Itsyhome)")
        XCTAssertEqual(regReq.jsonBody?["app_id"] as? String, "com.nickustinov.itsyhome")

        // All webhook calls go straight to user's own HA server, never cloudhook_url
        for call in transport.recorded.dropFirst() {
            XCTAssertEqual(call.url.absoluteString, "https://ha.local:8123/api/webhook/wh_abc123")
        }

        // State update contains both sensors + Active attributes
        let updateReq = transport.recorded[3]
        XCTAssertEqual(updateReq.jsonBody?["type"] as? String, "update_sensor_states")
        let items = updateReq.jsonBody?["data"] as? [[String: Any]] ?? []
        XCTAssertEqual(items.count, 2)
        let activeItem = items.first { ($0["unique_id"] as? String) == "itsyhome_active" }
        let attrs = activeItem?["attributes"] as? [String: Any]
        XCTAssertEqual(attrs?["locked"] as? Bool, false)
        XCTAssertEqual(attrs?["idle_seconds"] as? Int, 12)
    }

    func test410GoneClearsRegistrationAndReRegistersOnce() async {
        let transport = MockHATransport()
        let store = InMemoryRegistrationStore()
        let serverKey = HAMacSensorPublisher.serverStorageKey(for: URL(string: "http://ha.local:8123")!)
        store.save(
            HAMobileAppRegistration(webhookId: "stale_wh", registeredSensorIds: ["itsyhome_camera_in_use"]),
            serverKey: serverKey
        )

        transport.responder = { req in
            if req.url!.path.contains("stale_wh") {
                return (Data(), 410)
            }
            if req.url!.path.hasSuffix("/api/mobile_app/registrations") {
                return (try JSONSerialization.data(withJSONObject: ["webhook_id": "fresh_wh"]), 201)
            }
            return (Data("{}".utf8), 200)
        }

        let publisher = HAMacSensorPublisher(
            transport: transport,
            store: store,
            credentialsProvider: { (URL(string: "http://ha.local:8123")!, "tok") },
            deviceIdProvider: { "itsyhome-test" },
            deviceNameProvider: { "Mac (Itsyhome)" }
        )

        var snap = MacSensorSnapshot()
        snap.camera = true
        await publisher.syncAndPublish(enabled: [.camera], snapshot: snap)

        XCTAssertEqual(publisher.status, .connected)
        XCTAssertEqual(store.load(serverKey: serverKey)?.webhookId, "fresh_wh")
    }

    func testHttpBaseURLNormalizesWebSocketURL() {
        let ws = URL(string: "wss://home.example.com:8123/api/websocket")!
        XCTAssertEqual(HAMacSensorPublisher.httpBaseURL(from: ws).absoluteString, "https://home.example.com:8123")

        let http = URL(string: "http://192.168.1.50:8123/")!
        XCTAssertEqual(HAMacSensorPublisher.httpBaseURL(from: http).absoluteString, "http://192.168.1.50:8123")
    }
}
