//
//  HAMacSensorPublisher.swift
//  macOSBridge
//
//  Publishes Mac sensors to Home Assistant as persistent mobile_app entities
//  under a device named "<Mac> (Itsyhome)" using the user's own HA server URL
//  and access token (never a third-party relay). Handles per-server webhook
//  storage for Wi-Fi network auto-switch and recovers cleanly from HTTP 410 Gone.
//

import Foundation
import Security
import os.log

/// Minimal HTTP transport abstraction so registration, sensor registration,
/// state updates, and 410 recovery can be unit-tested without live network calls.
protocol HAMacSensorHTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

struct URLSessionHAMacSensorTransport: HAMacSensorHTTPTransport {
    private let session: URLSession

    init(timeout: TimeInterval = 10) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        self.session = URLSession(configuration: config)
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HAMacSensorError.invalidResponse
        }
        return (data, http)
    }
}

enum HAMacSensorError: LocalizedError, Equatable {
    case notConfigured
    case invalidURL
    case invalidResponse
    case unauthorized
    case mobileAppUnavailable
    case registrationDeleted
    case serverError(Int)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return String(localized: "mac_sensors.ha_error.not_configured", defaultValue: "Home Assistant is not connected.", bundle: .macOSBridge)
        case .invalidURL:
            return String(localized: "mac_sensors.ha_error.invalid_url", defaultValue: "Invalid Home Assistant server URL.", bundle: .macOSBridge)
        case .invalidResponse:
            return String(localized: "mac_sensors.ha_error.invalid_response", defaultValue: "Unexpected response from Home Assistant.", bundle: .macOSBridge)
        case .unauthorized:
            return String(localized: "mac_sensors.ha_error.unauthorized", defaultValue: "Home Assistant rejected the token for device registration.", bundle: .macOSBridge)
        case .mobileAppUnavailable:
            return String(localized: "mac_sensors.ha_error.mobile_app_unavailable", defaultValue: "The Mobile App integration is not enabled in Home Assistant.", bundle: .macOSBridge)
        case .registrationDeleted:
            return String(localized: "mac_sensors.ha_error.registration_deleted", defaultValue: "Device was removed in Home Assistant – re-registering.", bundle: .macOSBridge)
        case .serverError(let code):
            return String(localized: "mac_sensors.ha_error.server_error", defaultValue: "Home Assistant returned HTTP \(code).", bundle: .macOSBridge)
        }
    }
}

/// Persisted mobile_app registration for one Home Assistant server.
struct HAMobileAppRegistration: Codable, Equatable {
    let webhookId: String
    var registeredSensorIds: Set<String>
}

/// Keychain store for per-server mobile_app registrations.
protocol HAMacSensorRegistrationStore {
    func load(serverKey: String) -> HAMobileAppRegistration?
    func save(_ registration: HAMobileAppRegistration, serverKey: String)
    func delete(serverKey: String)
}

final class KeychainHAMacSensorRegistrationStore: HAMacSensorRegistrationStore {
    private let service = "com.nickustinov.itsyhome.ha.mobile_app"

    func load(serverKey: String) -> HAMobileAppRegistration? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverKey,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let decoded = try? JSONDecoder().decode(HAMobileAppRegistration.self, from: data) else {
            return nil
        }
        return decoded
    }

    func save(_ registration: HAMobileAppRegistration, serverKey: String) {
        guard let data = try? JSONEncoder().encode(registration) else { return }
        delete(serverKey: serverKey)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverKey,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    func delete(serverKey: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverKey
        ]
        SecItemDelete(query as CFDictionary)
    }
}

@MainActor
final class HAMacSensorPublisher {

    enum Status: Equatable {
        case idle
        case connected
        case error(String)
    }

    static let statusChangedNotification = Notification.Name("haMacSensorStatusChanged")

    private(set) var status: Status = .idle {
        didSet {
            if status != oldValue {
                NotificationCenter.default.post(name: Self.statusChangedNotification, object: nil)
            }
        }
    }

    private let logger = Logger(subsystem: "com.nickustinov.itsyhome.macOSBridge", category: "HAMacSensors")
    private let transport: any HAMacSensorHTTPTransport
    private let store: any HAMacSensorRegistrationStore
    private let credentialsProvider: () -> (serverURL: URL, accessToken: String)?
    private let deviceIdProvider: () -> String
    private let deviceNameProvider: () -> String

    init(
        transport: any HAMacSensorHTTPTransport = URLSessionHAMacSensorTransport(),
        store: any HAMacSensorRegistrationStore = KeychainHAMacSensorRegistrationStore(),
        credentialsProvider: @escaping () -> (serverURL: URL, accessToken: String)? = {
            guard let url = HAAuthManager.shared.effectiveServerURL,
                  let token = HAAuthManager.shared.effectiveAccessToken else { return nil }
            return (url, token)
        },
        deviceIdProvider: @escaping () -> String = { HAMacSensorPublisher.stableDeviceId() },
        deviceNameProvider: @escaping () -> String = { "\(MacDeviceIdentity.computerName) (Itsyhome)" }
    ) {
        self.transport = transport
        self.store = store
        self.credentialsProvider = credentialsProvider
        self.deviceIdProvider = deviceIdProvider
        self.deviceNameProvider = deviceNameProvider
    }

    // MARK: - Public API

    /// Ensure device & enabled sensors are registered, then push current states.
    func syncAndPublish(
        enabled: Set<MacSensorKind>,
        disabledJustNow: Set<MacSensorKind> = [],
        snapshot: MacSensorSnapshot
    ) async {
        guard !enabled.isEmpty || !disabledJustNow.isEmpty else {
            status = .idle
            return
        }
        guard let creds = credentialsProvider() else {
            status = .error(HAMacSensorError.notConfigured.localizedDescription)
            return
        }

        let baseURL = Self.httpBaseURL(from: creds.serverURL)
        let serverKey = Self.serverStorageKey(for: baseURL)

        do {
            var reg = try await ensureRegistered(
                baseURL: baseURL,
                token: creds.accessToken,
                serverKey: serverKey
            )

            // Register any enabled sensor not yet registered on this server.
            for kind in MacSensorKind.allCases where enabled.contains(kind) {
                if !reg.registeredSensorIds.contains(kind.haUniqueId) {
                    try await registerSensor(
                        kind,
                        initialState: snapshot[kind],
                        attributes: kind == .active ? snapshot.activeAttributes.dictionary : nil,
                        baseURL: baseURL,
                        webhookId: reg.webhookId
                    )
                    reg.registeredSensorIds.insert(kind.haUniqueId)
                    store.save(reg, serverKey: serverKey)
                }
            }

            try await pushStates(
                enabled: enabled,
                disabled: disabledJustNow,
                snapshot: snapshot,
                baseURL: baseURL,
                webhookId: reg.webhookId
            )

            status = enabled.isEmpty ? .idle : .connected
        } catch HAMacSensorError.registrationDeleted {
            // User deleted the Itsyhome device in HA – clear stored webhook and re-register once.
            logger.warning("HA returned 410 Gone – clearing registration and re-registering")
            store.delete(serverKey: serverKey)
            guard !enabled.isEmpty else {
                status = .idle
                return
            }
            do {
                var fresh = try await registerDevice(baseURL: baseURL, token: creds.accessToken)
                for kind in MacSensorKind.allCases where enabled.contains(kind) {
                    try await registerSensor(
                        kind,
                        initialState: snapshot[kind],
                        attributes: kind == .active ? snapshot.activeAttributes.dictionary : nil,
                        baseURL: baseURL,
                        webhookId: fresh.webhookId
                    )
                    fresh.registeredSensorIds.insert(kind.haUniqueId)
                }
                store.save(fresh, serverKey: serverKey)
                status = .connected
            } catch {
                logger.error("HA re-registration failed: \(error.localizedDescription)")
                status = .error(error.localizedDescription)
            }
        } catch {
            logger.error("HA Mac sensor sync failed: \(error.localizedDescription)")
            status = .error(error.localizedDescription)
        }
    }

    /// Push state updates only (used on sensor state transitions and sleep flush).
    func publishUpdate(
        kinds: Set<MacSensorKind>,
        enabled: Set<MacSensorKind>,
        snapshot: MacSensorSnapshot
    ) async {
        let relevant = kinds.intersection(enabled)
        guard !relevant.isEmpty else { return }
        await syncAndPublish(enabled: enabled, snapshot: snapshot)
    }

    /// Best-effort synchronous-friendly sleep/quit flush reporting all enabled sensors as false.
    func flushAllOff(enabled: Set<MacSensorKind>, snapshot: MacSensorSnapshot) async {
        guard !enabled.isEmpty, let creds = credentialsProvider() else { return }
        let baseURL = Self.httpBaseURL(from: creds.serverURL)
        let serverKey = Self.serverStorageKey(for: baseURL)
        guard let reg = store.load(serverKey: serverKey) else { return }

        var offSnapshot = snapshot
        offSnapshot.microphone = false
        offSnapshot.camera = false
        offSnapshot.active = false
        offSnapshot.activeAttributes.sleeping = true

        try? await pushStates(
            enabled: enabled,
            disabled: [],
            snapshot: offSnapshot,
            baseURL: baseURL,
            webhookId: reg.webhookId
        )
    }

    // MARK: - Registration & Webhook requests

    private func ensureRegistered(
        baseURL: URL,
        token: String,
        serverKey: String
    ) async throws -> HAMobileAppRegistration {
        if let existing = store.load(serverKey: serverKey) {
            return existing
        }
        let reg = try await registerDevice(baseURL: baseURL, token: token)
        store.save(reg, serverKey: serverKey)
        return reg
    }

    private func registerDevice(baseURL: URL, token: String) async throws -> HAMobileAppRegistration {
        let url = baseURL.appendingPathComponent("api/mobile_app/registrations")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "4.0.0"
        let body: [String: Any] = [
            "device_id": deviceIdProvider(),
            "app_id": "com.nickustinov.itsyhome",
            "app_name": "Itsyhome",
            "app_version": appVersion,
            "device_name": deviceNameProvider(),
            "manufacturer": "Apple",
            "model": MacDeviceIdentity.modelIdentifier,
            "os_name": "macOS",
            "os_version": MacDeviceIdentity.osVersionString,
            "supports_encryption": false
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await transport.send(request)
        switch response.statusCode {
        case 200...299:
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let webhookId = json["webhook_id"] as? String, !webhookId.isEmpty else {
                throw HAMacSensorError.invalidResponse
            }
            logger.info("Registered Mac with Home Assistant mobile_app")
            return HAMobileAppRegistration(webhookId: webhookId, registeredSensorIds: [])
        case 401, 403:
            throw HAMacSensorError.unauthorized
        case 404:
            throw HAMacSensorError.mobileAppUnavailable
        default:
            throw HAMacSensorError.serverError(response.statusCode)
        }
    }

    private func registerSensor(
        _ kind: MacSensorKind,
        initialState: Bool,
        attributes: [String: Any]?,
        baseURL: URL,
        webhookId: String
    ) async throws {
        var sensorData: [String: Any] = [
            "unique_id": kind.haUniqueId,
            "name": kind.haName,
            "type": "binary_sensor",
            "icon": kind.haIcon,
            "state": initialState
        ]
        if let attributes {
            sensorData["attributes"] = attributes
        }
        let payload: [String: Any] = [
            "type": "register_sensor",
            "data": sensorData
        ]
        try await postWebhook(payload: payload, baseURL: baseURL, webhookId: webhookId)
    }

    private func pushStates(
        enabled: Set<MacSensorKind>,
        disabled: Set<MacSensorKind>,
        snapshot: MacSensorSnapshot,
        baseURL: URL,
        webhookId: String
    ) async throws {
        var entries: [[String: Any]] = []
        for kind in MacSensorKind.allCases where enabled.contains(kind) {
            var entry: [String: Any] = [
                "unique_id": kind.haUniqueId,
                "type": "binary_sensor",
                "icon": kind.haIcon,
                "state": snapshot[kind]
            ]
            if kind == .active {
                entry["attributes"] = snapshot.activeAttributes.dictionary
            }
            entries.append(entry)
        }
        for kind in MacSensorKind.allCases where disabled.contains(kind) {
            entries.append([
                "unique_id": kind.haUniqueId,
                "type": "binary_sensor",
                "icon": kind.haIcon,
                "state": NSNull()
            ])
        }
        guard !entries.isEmpty else { return }

        let payload: [String: Any] = [
            "type": "update_sensor_states",
            "data": entries
        ]
        try await postWebhook(payload: payload, baseURL: baseURL, webhookId: webhookId)
    }

    private func postWebhook(payload: [String: Any], baseURL: URL, webhookId: String) async throws {
        let url = baseURL.appendingPathComponent("api/webhook/\(webhookId)")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (_, response) = try await transport.send(request)
        switch response.statusCode {
        case 200...299:
            return
        case 410:
            throw HAMacSensorError.registrationDeleted
        case 401, 403:
            throw HAMacSensorError.unauthorized
        case 404:
            throw HAMacSensorError.mobileAppUnavailable
        default:
            throw HAMacSensorError.serverError(response.statusCode)
        }
    }

    // MARK: - Helpers

    /// Normalize a configured URL (which may be ws://, wss://, or include /api/websocket)
    /// into its clean HTTP(S) base URL.
    static func httpBaseURL(from url: URL) -> URL {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        if comps.scheme == "ws" { comps.scheme = "http" }
        if comps.scheme == "wss" { comps.scheme = "https" }
        if comps.path.hasSuffix("/api/websocket") {
            comps.path = String(comps.path.dropLast("/api/websocket".count))
        }
        while comps.path.hasSuffix("/") && comps.path.count > 1 {
            comps.path.removeLast()
        }
        if comps.path == "/" { comps.path = "" }
        comps.query = nil
        comps.fragment = nil
        return comps.url ?? url
    }

    /// Stable per-server storage key for Keychain registrations.
    static func serverStorageKey(for url: URL) -> String {
        let base = httpBaseURL(from: url)
        return base.absoluteString.lowercased()
    }

    private nonisolated static func stableDeviceId() -> String {
        let key = "haMacSensorStableDeviceId"
        if let existing = UserDefaults.standard.string(forKey: key), !existing.isEmpty {
            return existing
        }
        let suffix = MacDeviceIdentity.hardwareUUID ?? UUID().uuidString
        let id = "itsyhome-\(suffix.lowercased())"
        UserDefaults.standard.set(id, forKey: key)
        return id
    }
}
