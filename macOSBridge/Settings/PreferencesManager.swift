//
//  PreferencesManager.swift
//  macOSBridge
//
//  Manages user preferences for favourites and settings
//  Per-home settings are keyed by home ID
//

import AppKit
import Foundation
import ServiceManagement

final class PreferencesManager {

    static let shared = PreferencesManager()

    static let preferencesChangedNotification = Notification.Name("PreferencesManagerDidChange")

    // Current home context - must be set before accessing per-home preferences
    var currentHomeId: String?
    var currentHomeName: String?

    enum Keys {
        // Global settings
        static let launchAtLogin = "launchAtLogin"
        static let camerasEnabled = "camerasEnabled"
        static let doorbellNotifications = "doorbellNotifications"
        static let doorbellSound = "doorbellSound"
        static let doorbellAutoClose = "doorbellAutoClose"
        static let doorbellAutoCloseDelay = "doorbellAutoCloseDelay"
        static let temperatureUnit = "temperatureUnit"
        static let entityCategoryFilter = "entityCategoryFilter"
        static let simpleLightControls = "simpleLightControls"
        static let sensorSummary = "sensorSummary"
        static let historyEnabled = "historyEnabled"

        // Per-home settings (use with homeKey helper)
        static let orderedFavouriteIds = "orderedFavouriteIds"
        static let favouriteSceneIds = "favouriteSceneIds"
        static let favouriteServiceIds = "favouriteServiceIds"
        static let hiddenSceneIds = "hiddenSceneIds"
        static let hiddenServiceIds = "hiddenServiceIds"
        static let hideScenesSection = "hideScenesSection"
        static let hideBatteriesSection = "hideBatteriesSection"
        static let hideOtherSection = "hideOtherSection"
        static let hiddenRoomIds = "hiddenRoomIds"
        static let deviceGroups = "deviceGroups"
        static let hiddenCameraIds = "hiddenCameraIds"
        static let cameraOrder = "cameraOrder"
        static let cameraOverlayAccessories = "cameraOverlayAccessories"
        static let roomOrder = "roomOrder"
        static let menuLayout = "menuLayout"
        static let sceneOrder = "sceneOrder"
        static let pinnedServiceIds = "pinnedServiceIds"
        static let pinnedServiceShowName = "pinnedServiceShowName"
        static let globalGroupOrder = "globalGroupOrder"
        static let groupOrderByRoom = "groupOrderByRoom"
        static let accessoryOrderByRoom = "accessoryOrderByRoom"
        static let favouriteGroupIds = "favouriteGroupIds"
        static let customIcons = "customIcons"
    }

    let defaults = UserDefaults.standard

    private init() {
        // Register defaults
        defaults.register(defaults: [
            Keys.launchAtLogin: false,
            Keys.doorbellNotifications: true,
            Keys.doorbellSound: true,
            Keys.doorbellAutoClose: false,
            Keys.doorbellAutoCloseDelay: 60,
            Keys.temperatureUnit: "system",
            Keys.entityCategoryFilter: "hideAll",
            Keys.simpleLightControls: false,
            Keys.sensorSummary: true,
            Keys.historyEnabled: false
        ])

        // Sync launch at login state with system on init
        syncLaunchAtLoginState()
    }

    // MARK: - Per-home key helper

    func homeKey(_ base: String) -> String {
        guard let homeId = currentHomeId else {
            // Fallback to global key if no home set (shouldn't happen in normal use)
            return base
        }
        return "\(base)_\(homeId)"
    }

    // MARK: - Launch at login state

    private func syncLaunchAtLoginState() {
        let shouldLaunch = defaults.bool(forKey: Keys.launchAtLogin)
        let currentStatus = SMAppService.mainApp.status

        // Only update if out of sync
        if shouldLaunch && currentStatus != .enabled {
            try? SMAppService.mainApp.register()
        } else if !shouldLaunch && currentStatus == .enabled {
            try? SMAppService.mainApp.unregister()
        }
    }

    // MARK: - Launch at login (global)

    var launchAtLogin: Bool {
        get { defaults.bool(forKey: Keys.launchAtLogin) }
        set {
            defaults.set(newValue, forKey: Keys.launchAtLogin)
            updateLaunchAtLoginState(newValue)
            postNotification()
        }
    }

    private func updateLaunchAtLoginState(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            print("Failed to update launch at login: \(error)")
        }
    }

    // MARK: - Cameras enabled (global)

    var camerasEnabled: Bool {
        get { defaults.bool(forKey: Keys.camerasEnabled) }
        set {
            defaults.set(newValue, forKey: Keys.camerasEnabled)
            postNotification()
        }
    }

    // MARK: - Doorbell notifications (global)

    var doorbellNotifications: Bool {
        get { defaults.bool(forKey: Keys.doorbellNotifications) }
        set {
            defaults.set(newValue, forKey: Keys.doorbellNotifications)
            postNotification()
        }
    }

    var doorbellSound: Bool {
        get { defaults.bool(forKey: Keys.doorbellSound) }
        set {
            defaults.set(newValue, forKey: Keys.doorbellSound)
            postNotification()
        }
    }

    // MARK: - Temperature unit (global)

    var temperatureUnit: String {
        get { defaults.string(forKey: Keys.temperatureUnit) ?? "system" }
        set {
            defaults.set(newValue, forKey: Keys.temperatureUnit)
            postNotification()
        }
    }

    // MARK: - Entity category filter (global)

    var entityCategoryFilter: String {
        get { defaults.string(forKey: Keys.entityCategoryFilter) ?? "hideAll" }
        set {
            defaults.set(newValue, forKey: Keys.entityCategoryFilter)
            postNotification()
        }
    }

    // MARK: - Simple light controls (global)

    var simpleLightControls: Bool {
        get { defaults.bool(forKey: Keys.simpleLightControls) }
        set {
            defaults.set(newValue, forKey: Keys.simpleLightControls)
            postNotification()
        }
    }

    // MARK: - Sensor summary (global)

    /// When on, temperature/humidity sensors are shown as a single aggregated
    /// range row per room; when off, each is shown as an individual row.
    var sensorSummary: Bool {
        get { defaults.bool(forKey: Keys.sensorSummary) }
        set {
            defaults.set(newValue, forKey: Keys.sensorSummary)
            postNotification()
        }
    }

    // MARK: - Doorbell auto-close (global)

    /// Seconds until a camera popup that opened by itself closes; nil = never.
    var cameraAutoCloseDelay: Int? {
        get { doorbellAutoClose ? doorbellAutoCloseDelay : nil }
        set {
            if let newValue {
                doorbellAutoCloseDelay = newValue
            }
            doorbellAutoClose = newValue != nil
        }
    }

    var doorbellAutoClose: Bool {
        get { defaults.bool(forKey: Keys.doorbellAutoClose) }
        set {
            defaults.set(newValue, forKey: Keys.doorbellAutoClose)
            postNotification()
        }
    }

    var doorbellAutoCloseDelay: Int {
        get { defaults.integer(forKey: Keys.doorbellAutoCloseDelay) }
        set {
            defaults.set(newValue, forKey: Keys.doorbellAutoCloseDelay)
            postNotification()
        }
    }

    // MARK: - Sensor history (global)

    /// When on, sensor readings are stored for 30 days and shown as an
    /// expandable chart in each sensor's submenu. Opt-in (default off) and
    /// Pro-gated in the UI; the store itself also checks Pro status before
    /// recording.
    var historyEnabled: Bool {
        get { defaults.bool(forKey: Keys.historyEnabled) }
        set {
            defaults.set(newValue, forKey: Keys.historyEnabled)
            postNotification()
        }
    }

    // MARK: - Notification

    func postNotification() {
        NotificationCenter.default.post(name: Self.preferencesChangedNotification, object: nil)
    }
}
