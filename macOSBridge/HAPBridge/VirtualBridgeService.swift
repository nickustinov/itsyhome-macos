//
//  VirtualBridgeService.swift
//  macOSBridge
//
//  Publishes the VirtualDeviceStore's devices and enabled Mac sensors over HAP
//  (hap-swift) as bridged accessories. Persists the identity triad (deviceID,
//  identity, pairings) plus HAP configuration number (c#) and hardware UUID
//  (IOPlatformUUID) so pairings survive restarts, already-paired homes discover
//  added sensors, and Migration Assistant copies never impersonate the old Mac.
//

import Foundation
import HAPCore
import HAPSwift
import HAPApple
import os.log

// `macOSBridge` has its own `AccessoryInfo`, so the HAP one is referred to as
// `HAPCore.AccessoryInfo` to disambiguate.
private typealias HAPInfo = HAPCore.AccessoryInfo

@MainActor
final class VirtualBridgeService {

    static let shared = VirtualBridgeService()

    static let statusChangedNotification = Notification.Name("virtualBridgeStatusChanged")

    /// 4-char HAP setup ID: hashed with the device ID into the mDNS "sh" record
    /// by the advertiser, and embedded in the pairing QR code so the Home app
    /// can match the scanned code to this bridge.
    static let setupID = "ACMN"

    enum Status: Equatable { case stopped, starting, running, error(String) }
    private(set) var status: Status = .stopped {
        didSet { NotificationCenter.default.post(name: Self.statusChangedNotification, object: nil) }
    }

    private let logger = os.Logger(subsystem: "com.nickustinov.itsyhome.macOSBridge", category: "HAP")
    private let store: VirtualDeviceStore

    private var bridge: HAPBridge?
    private var service: AppleHAPService?
    private var started = false

    /// aid -> resolved detected-characteristic iid (filled after addAccessory).
    private var stateIIDs: [UInt64: UInt64] = [:]

    /// Currently desired Mac sensors & their latest state.
    private var enabledMacSensors: Set<MacSensorKind> = []
    private var macSensorStates = MacSensorSnapshot()
    private var publishedMacSensors: Set<MacSensorKind> = []

    private init(store: VirtualDeviceStore = .shared) {
        self.store = store
    }

    /// Friendly Mac-specific bridge name so multiple Macs in one home are distinct.
    nonisolated static var bridgeDisplayName: String {
        "Itsyhome – \(MacDeviceIdentity.computerName)"
    }

    /// The user-facing setup code (XXX-XX-XXX), persisted; shown in Settings.
    nonisolated var setupCode: String { PreferencesManager.shared.virtualBridgeSetupCode }

    /// Whether any accessory (virtual device or enabled Mac sensor) is configured.
    private var hasAnyConfiguredAccessory: Bool {
        !store.devices.isEmpty || !enabledMacSensors.isEmpty
    }

    /// Whether the bridge has at least one saved HomeKit pairing on disk.
    nonisolated var isPaired: Bool {
        let url = Self.supportDir().appendingPathComponent("pairings.json")
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) else {
            return false
        }
        if let arr = json as? [Any] { return !arr.isEmpty }
        if let dict = json as? [String: Any] { return !dict.isEmpty }
        return false
    }

    // MARK: Lifecycle

    /// Start only when the user shares sensors, Pro is active, and we are in
    /// HomeKit mode.
    nonisolated func startIfEnabled() {
        guard PlatformManager.shared.selectedPlatform == .homeKit,
              ProStatusCache.shared.isPro,
              PreferencesManager.shared.sensorSharingEnabled else { return }
        Task { await start() }
    }

    /// Publish all current devices + enabled Mac sensors and start advertising.
    /// Idempotent. No-op if nothing is configured to publish.
    func start() async {
        guard !started else { return }
        if ProStatusCache.shared.isPro && PlatformManager.shared.selectedPlatform == .homeKit {
            enabledMacSensors = PreferencesManager.shared.enabledMacSensors
        }
        guard hasAnyConfiguredAccessory else { return }
        started = true
        status = .starting

        Self.resetIfMigratedToDifferentMac(logger: logger)

        let deviceID = Self.stableDeviceID()
        let serialSuffix = deviceID.replacingOccurrences(of: ":", with: "")
        let bridge = HAPBridge(info: HAPInfo(
            name: Self.bridgeDisplayName,
            manufacturer: "Itsyhome",
            model: "VirtualBridge",
            serialNumber: "IH-\(serialSuffix)",
            firmwareRevision: "2.0"
        ))
        self.bridge = bridge

        let savedConfig = Self.loadConfigurationNumber()
        await bridge.restoreConfigurationNumber(savedConfig)
        await bridge.addAccessoryChangeHandler { newConfigNumber in
            Self.saveConfigurationNumber(newConfigNumber)
        }

        do {
            let previousLayout = Self.loadPublishedLayoutSignature()
            let nextLayout = currentLayoutSignature()

            await bridge.beginBatchUpdate()
            for device in store.devices { await publish(device, on: bridge) }
            publishedMacSensors.removeAll()
            for kind in MacSensorKind.allCases where enabledMacSensors.contains(kind) {
                await publishMacSensor(kind, on: bridge)
            }
            if previousLayout == nil || previousLayout == nextLayout {
                // Keep saved c# intact when relaunching with the exact same accessories.
                await bridge.endBatchUpdate()
                await bridge.restoreConfigurationNumber(savedConfig)
            } else {
                // Accessories changed while stopped – bump c# so paired hubs re-fetch /accessories.
                await bridge.endBatchUpdate()
            }
            Self.savePublishedLayoutSignature(nextLayout)

            let service = AppleHAPService(
                bridge: bridge,
                setupCode: setupCode,
                deviceID: deviceID,
                setupID: Self.setupID,
                identity: Self.stableIdentity(),
                pairingStore: FilePairingStore(fileURL: Self.supportDir().appendingPathComponent("pairings.json")) {
                    Task { @MainActor in
                        NotificationCenter.default.post(name: Self.statusChangedNotification, object: nil)
                    }
                }
            )
            self.service = service
            try await service.start()
            status = .running
            logger.info("HAP bridge started, \(self.store.devices.count) virtual device(s), \(self.publishedMacSensors.count) Mac sensor(s)")
        } catch {
            started = false
            self.bridge = nil
            self.service = nil
            publishedMacSensors.removeAll()
            status = .error(error.localizedDescription)
            logger.error("HAP bridge failed to start: \(error.localizedDescription)")
        }
    }

    func stop() async {
        await service?.stop()
        service = nil
        bridge = nil
        stateIIDs.removeAll()
        publishedMacSensors.removeAll()
        started = false
        status = .stopped
    }

    /// Add a user virtual device live (or boot the bridge if this is the first accessory).
    func addDevice(_ device: VirtualDevice) async {
        guard started, let bridge else { startIfEnabled(); return }
        await publish(device, on: bridge)
        Self.savePublishedLayoutSignature(currentLayoutSignature())
    }

    func removeDevice(aid: UInt64) async {
        guard let bridge else { return }
        await bridge.removeAccessory(aid: aid)
        stateIIDs[aid] = nil
        Self.savePublishedLayoutSignature(currentLayoutSignature())
        if !hasAnyConfiguredAccessory { await stop() }
    }

    /// Re-publish a device after an edit (name/type/role changed).
    func updateDevice(_ device: VirtualDevice) async {
        guard started, let bridge else { return }
        await bridge.removeAccessory(aid: device.aid)
        stateIIDs[device.aid] = nil
        await publish(device, on: bridge)
        Self.savePublishedLayoutSignature(currentLayoutSignature())
    }

    /// Full reset: stop, wipe the persisted identity triad + setup code + c#,
    /// then start fresh so the bridge advertises as a brand-new, unpaired accessory.
    func resetPairing() async {
        await stop()
        Self.deletePersistentState()
        PreferencesManager.shared.resetVirtualBridgeSetupCode()
        await start()
    }

    // MARK: Mac sensors

    /// Synchronize which Mac sensor accessories are published on the bridge.
    /// Each sensor has its own reserved AID, so toggling one never touches the others.
    func syncMacSensors(enabled: Set<MacSensorKind>, states: MacSensorSnapshot) async {
        enabledMacSensors = enabled
        macSensorStates = states

        // Not sharing: the bridge is stopping, and its accessories must stay
        // on it, or Apple Home forgets their rooms and automations
        guard PlatformManager.shared.selectedPlatform == .homeKit,
              ProStatusCache.shared.isPro,
              PreferencesManager.shared.sensorSharingEnabled else {
            return
        }

        if !started {
            if hasAnyConfiguredAccessory {
                await start()
            }
            return
        }

        guard let bridge else { return }

        let toRemove = publishedMacSensors.subtracting(enabled)
        let toAdd = enabled.subtracting(publishedMacSensors)

        if !toRemove.isEmpty || !toAdd.isEmpty {
            await bridge.beginBatchUpdate()
            for kind in toRemove {
                await bridge.removeAccessory(aid: kind.hapAID)
                stateIIDs[kind.hapAID] = nil
                publishedMacSensors.remove(kind)
            }
            for kind in MacSensorKind.allCases where toAdd.contains(kind) {
                await publishMacSensor(kind, on: bridge)
            }
            await bridge.endBatchUpdate()
            Self.savePublishedLayoutSignature(currentLayoutSignature())
        }

        // Sensors that were published already can have a new state too, such as
        // after a change of the idle time
        for kind in publishedMacSensors {
            await setMacSensorState(kind, on: macSensorStates[kind])
        }

        if !hasAnyConfiguredAccessory {
            await stop()
        }
    }

    /// Push a single Mac sensor's state outward to Apple Home.
    func setMacSensorState(_ kind: MacSensorKind, on: Bool) async {
        macSensorStates[kind] = on
        guard let bridge, let iid = stateIIDs[kind.hapAID] else { return }
        await bridge.updateCharacteristic(aid: kind.hapAID, iid: iid, value: .uint8(on ? 1 : 0))
    }

    // MARK: State (virtual devices)

    func setState(aid: UInt64, on: Bool) async {
        guard let bridge, let iid = stateIIDs[aid] else { return }
        await bridge.updateCharacteristic(aid: aid, iid: iid, value: .uint8(on ? 1 : 0))
    }

    // MARK: Publishing

    private func publish(_ device: VirtualDevice, on bridge: HAPBridge) async {
        let info = HAPInfo(
            name: device.name, manufacturer: "Itsyhome",
            model: "Virtual-\(device.type.rawValue)", serialNumber: "VD-\(device.key)",
            firmwareRevision: "1.0")
        let aid = await bridge.addAccessory(
            info: info,
            services: [device.type.makeHAPService(startIID: 2)],
            aid: device.aid)
        if let iid = await Self.detectedIID(in: bridge, aid: aid, type: device.type) {
            stateIIDs[aid] = iid
            await bridge.updateCharacteristic(aid: aid, iid: iid, value: .uint8(device.state ? 1 : 0))
        }
    }

    private func publishMacSensor(_ kind: MacSensorKind, on bridge: HAPBridge) async {
        let macName = MacDeviceIdentity.computerName
        let deviceSuffix = Self.stableDeviceID().replacingOccurrences(of: ":", with: "")
        let info = HAPInfo(
            name: kind.homeKitAccessoryName(macName: macName),
            manufacturer: "Itsyhome",
            model: "MacSensor-\(kind.rawValue)",
            serialNumber: "MS-\(deviceSuffix)-\(kind.rawValue)",
            firmwareRevision: "1.0"
        )
        let aid = await bridge.addAccessory(
            info: info,
            services: [VirtualSensorType.occupancy.makeHAPService(startIID: 2)],
            aid: kind.hapAID
        )
        publishedMacSensors.insert(kind)
        if let iid = await Self.detectedIID(in: bridge, aid: aid, type: .occupancy) {
            stateIIDs[aid] = iid
            await bridge.updateCharacteristic(aid: aid, iid: iid, value: .uint8(macSensorStates[kind] ? 1 : 0))
        }
    }

    /// Find the detected-characteristic IID after addAccessory renumbers IIDs.
    static func detectedIID(in bridge: HAPBridge, aid: UInt64, type: VirtualSensorType) async -> UInt64? {
        for acc in await bridge.accessoryDatabase() where acc.aid == aid {
            for svc in acc.services {
                for char in svc.characteristics where char.type == type.detectedCharacteristic {
                    return char.iid
                }
            }
        }
        return nil
    }

    private func currentLayoutSignature() -> String {
        let vds = store.devices
            .sorted { $0.aid < $1.aid }
            .map { "\($0.aid):\($0.name):\($0.type.rawValue)" }
            .joined(separator: ",")
        let ms = enabledMacSensors
            .map(\.rawValue)
            .sorted()
            .joined(separator: ",")
        return "v=2|vd=[\(vds)]|ms=[\(ms)]"
    }

    // MARK: Migration Assistant guard

    /// Pure decision helper (unit-tested): returns true only when a persisted
    /// hardware UUID exists and does not match the current Mac's hardware UUID.
    nonisolated static func shouldResetForHardwareChange(storedHardwareUUID: String?, currentHardwareUUID: String?) -> Bool {
        guard let stored = storedHardwareUUID, !stored.isEmpty,
              let current = currentHardwareUUID, !current.isEmpty else {
            return false
        }
        return stored != current
    }

    private static func resetIfMigratedToDifferentMac(logger: os.Logger) {
        let dir = supportDir()
        let hwURL = dir.appendingPathComponent("hardwareUUID")
        let deviceIDURL = dir.appendingPathComponent("deviceID")
        let currentHW = MacDeviceIdentity.hardwareUUID
        let storedHW = (try? Data(contentsOf: hwURL)).flatMap { String(data: $0, encoding: .utf8) }

        if shouldResetForHardwareChange(storedHardwareUUID: storedHW, currentHardwareUUID: currentHW) {
            logger.warning("Hardware UUID changed (Migration Assistant) – resetting HAP bridge identity")
            deletePersistentState()
            PreferencesManager.shared.resetVirtualBridgeSetupCode()
        }

        if let currentHW, (storedHW != currentHW || !FileManager.default.fileExists(atPath: deviceIDURL.path)) {
            try? Data(currentHW.utf8).write(to: hwURL, options: .atomic)
        }
    }

    // MARK: Persistence (identity triad + c# + layout signature)

    private static func stableDeviceID() -> String {
        let url = supportDir().appendingPathComponent("deviceID")
        if let data = try? Data(contentsOf: url),
           let id = String(data: data, encoding: .utf8), !id.isEmpty { return id }
        let id = (0..<6).map { _ in String(format: "%02X", Int.random(in: 0...255)) }.joined(separator: ":")
        try? Data(id.utf8).write(to: url, options: .atomic)
        return id
    }

    private static func stableIdentity() -> HAPIdentity {
        if let data = HAPIdentityKeychain.load(), let identity = try? HAPIdentity(privateKeyData: data) {
            return identity
        }
        let identity = HAPIdentity()
        HAPIdentityKeychain.save(identity.privateKeyData)
        return identity
    }

    private static func loadConfigurationNumber() -> Int {
        let url = supportDir().appendingPathComponent("configNumber")
        if let data = try? Data(contentsOf: url),
           let str = String(data: data, encoding: .utf8),
           let num = Int(str.trimmingCharacters(in: .whitespacesAndNewlines)),
           num >= 1 {
            return num
        }
        return 1
    }

    private nonisolated static func saveConfigurationNumber(_ n: Int) {
        let url = supportDir().appendingPathComponent("configNumber")
        try? Data("\(max(1, n))".utf8).write(to: url, options: .atomic)
    }

    private static func loadPublishedLayoutSignature() -> String? {
        let url = supportDir().appendingPathComponent("layoutSignature")
        guard let data = try? Data(contentsOf: url),
              let str = String(data: data, encoding: .utf8), !str.isEmpty else {
            return nil
        }
        return str
    }

    private static func savePublishedLayoutSignature(_ signature: String) {
        let url = supportDir().appendingPathComponent("layoutSignature")
        try? Data(signature.utf8).write(to: url, options: .atomic)
    }

    private static func deletePersistentState() {
        HAPIdentityKeychain.delete()
        let dir = supportDir()
        for name in ["deviceID", "pairings.json", "configNumber", "layoutSignature", "hardwareUUID"] {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
        }
    }

    private nonisolated static func supportDir() -> URL {
        let base = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)) ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("Itsyhome/hap", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
