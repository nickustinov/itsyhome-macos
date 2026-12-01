//
//  CloudSyncManager.swift
//  macOSBridge
//
//  Manages iCloud sync using NSUbiquitousKeyValueStore for Pro users
//

import Foundation
import os.log

private let logger = Logger(subsystem: "com.nickustinov.itsyhome", category: "CloudSync")

final class CloudSyncManager {

    static let shared = CloudSyncManager()

    static let syncStatusChangedNotification = Notification.Name("CloudSyncManagerStatusChanged")

    private let defaults = UserDefaults.standard
    private let cloudStore: CloudKeyValueStore

    private var isListening = false
    private var isSyncing = false
    private var isApplyingCloudChanges = false
    private var translator = CloudSyncTranslator()

    /// Homes whose cloud state has been pulled this run. Uploads are held
    /// back until the home's initial pull has happened – otherwise a fresh
    /// install (empty local arrays) uploads first and deletes the cloud keys
    /// the other Mac pushed, before ever reading them.
    private var pulledHomeIds: Set<String> = []

    /// By cloud key, the value this Mac and iCloud last agreed on. Only what
    /// differs from it is sent: iCloud keeps the latest write of a key, so
    /// sending a list that didn't change here could undo a change another Mac
    /// made in the meantime.
    private var agreedValues: [String: NSObject] = [:]

    private enum Keys {
        static let syncEnabled = "cloudSyncEnabled"
        static let lastSyncTimestamp = "cloudSyncLastTimestamp"
        static let knownNames = "cloudSyncKnownNames"
        static let joined = "cloudSyncJoined"
    }

    // MARK: - Synced keys

    private struct SyncedKey {
        enum Kind {
            case ids(CloudSyncTranslator.IdType)
            case deviceGroups
            case cameraOverlays
            case shortcuts
            case itemValues  // One text per item
        }

        let prefix: String
        let kind: Kind
        /// Synced since 3.4.0. Each Mac may have its own by now, so the first
        /// time they are joined instead of replaced.
        var joinsOnce = false

        init(_ prefix: String, _ kind: Kind, joinsOnce: Bool = false) {
            self.prefix = prefix
            self.kind = kind
            self.joinsOnce = joinsOnce
        }

        static let all = [
            SyncedKey("orderedFavouriteIds", .ids(.service)),
            SyncedKey("favouriteServiceIds", .ids(.service)),
            SyncedKey("hiddenServiceIds", .ids(.service)),
            SyncedKey("favouriteSceneIds", .ids(.scene)),
            SyncedKey("hiddenSceneIds", .ids(.scene)),
            SyncedKey("sceneOrder", .ids(.scene)),
            SyncedKey("hiddenRoomIds", .ids(.room)),
            SyncedKey("roomOrder", .ids(.room)),
            SyncedKey("hiddenCameraIds", .ids(.camera)),
            SyncedKey("cameraOrder", .ids(.camera)),
            SyncedKey("favouriteGroupIds", .ids(.group), joinsOnce: true),
            SyncedKey("pinnedServiceIds", .ids(.pin), joinsOnce: true),
            SyncedKey("cameraOverlayAccessories", .cameraOverlays),
            SyncedKey("deviceGroups", .deviceGroups),
            SyncedKey("shortcuts", .shortcuts),
            SyncedKey("customIcons", .itemValues),
            SyncedKey(CustomNames.key, .itemValues)
        ]
    }

    init(cloudStore: CloudKeyValueStore = NSUbiquitousKeyValueStore.default) {
        self.cloudStore = cloudStore
    }

    // MARK: - Menu data

    func updateMenuData(_ data: MenuData) {
        translator.updateMenuData(data)
        translator.updateGroupIds(Set(PreferencesManager.shared.deviceGroups.map { $0.id }))
        let hasRenames = learnNames()

        // The startup pull in startListening usually runs before HomeKit has
        // delivered any accessories (translator empty) and silently no-ops.
        // The arrival of menu data is the real "ready" signal – pull once per
        // home here, which also unblocks uploads for that home.
        guard isListening, ProStatusCache.shared.isPro, isSyncEnabled,
              let homeId = PreferencesManager.shared.currentHomeId else { return }
        if !pulledHomeIds.contains(homeId) {
            logger.info("Menu data ready – running initial pull for current home")
            isSyncing = true
            cloudStore.synchronize()
            pullFromCloudStore()
            isSyncing = false
        }
        // Gives the cloud the new names, for Macs that don't know the old ones
        if hasRenames {
            uploadChanges(afterRename: true)
        }
    }

    /// Names are learned with sync off as well, so that turning it on later
    /// doesn't lose what was renamed in between.
    private func learnNames() -> Bool {
        guard let homeId = PreferencesManager.shared.currentHomeId else { return false }
        let key = "\(Keys.knownNames)_\(homeId)"
        let saved = defaults.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(CloudSyncTranslator.KnownNames.self, from: $0) }
        translator.knownNames = saved ?? .init()
        let hasRenames = translator.learnNames()
        if translator.knownNames != saved, let data = try? JSONEncoder().encode(translator.knownNames) {
            defaults.set(data, forKey: key)
        }
        return hasRenames
    }

    // MARK: - Public API

    var isSyncEnabled: Bool {
        get { defaults.bool(forKey: Keys.syncEnabled) }
        set {
            defaults.set(newValue, forKey: Keys.syncEnabled)
            if newValue && ProStatusCache.shared.isPro {
                startListening()
                uploadChanges()
            } else if !newValue {
                stopListening()
            }
            NotificationCenter.default.post(name: Self.syncStatusChangedNotification, object: nil)
        }
    }

    var lastSyncTimestamp: Date? {
        get { defaults.object(forKey: Keys.lastSyncTimestamp) as? Date }
        set { defaults.set(newValue, forKey: Keys.lastSyncTimestamp) }
    }

    func startListening() {
        guard !isListening else { return }
        guard ProStatusCache.shared.isPro && isSyncEnabled else { return }

        isListening = true

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleCloudChange),
            name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: cloudStore
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLocalChange),
            name: PreferencesManager.preferencesChangedNotification,
            object: nil
        )

        // Pull cloud changes on startup (don't upload — let handleLocalChange handle uploads)
        isSyncing = true
        cloudStore.synchronize()
        pullFromCloudStore()
        isSyncing = false
    }

    func stopListening() {
        guard isListening else { return }
        isListening = false

        NotificationCenter.default.removeObserver(
            self,
            name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: cloudStore
        )
        NotificationCenter.default.removeObserver(
            self,
            name: PreferencesManager.preferencesChangedNotification,
            object: nil
        )
    }

    // MARK: - Sync handlers

    @objc private func handleCloudChange(_ notification: Notification) {
        guard !isSyncing else { return }
        guard let userInfo = notification.userInfo,
              let changeReason = userInfo[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int else {
            return
        }

        guard changeReason == NSUbiquitousKeyValueStoreServerChange ||
              changeReason == NSUbiquitousKeyValueStoreInitialSyncChange else {
            return
        }

        isSyncing = true
        pullFromCloudStore()
        isSyncing = false
    }

    @objc private func handleLocalChange(_ notification: Notification) {
        guard !isApplyingCloudChanges && !isSyncing else { return }
        guard ProStatusCache.shared.isPro && isSyncEnabled else { return }
        uploadChanges()
    }

    // MARK: - Pull

    func pullFromCloudStore() {
        guard let homeId = PreferencesManager.shared.currentHomeId,
              let homeName = PreferencesManager.shared.currentHomeName else {
            logger.info("Pull skipped – no current home selected yet")
            return
        }
        guard translator.hasData else {
            logger.info("Pull skipped – accessory data not loaded yet")
            return
        }

        // The pull ran with real data: uploads for this home are safe now.
        pulledHomeIds.insert(homeId)

        isApplyingCloudChanges = true

        let joins = SyncedKey.all.contains {
            $0.joinsOnce && !hasJoined($0, homeId: homeId) && cloudStore.object(forKey: "\($0.prefix)_\(homeName)") != nil
        }
        var appliedCount = SyncedKey.all.filter { pull($0, homeName: homeName, homeId: homeId) }.count
        if PreferencesManager.shared.restoreFavouriteGroups() {
            appliedCount += 1
        }
        if joins {
            uploadChanges()
        }

        logger.info("Pull complete – applied \(appliedCount) key(s)")

        if appliedCount > 0 {
            lastSyncTimestamp = Date()
            DispatchQueue.main.async { [self] in
                NotificationCenter.default.post(
                    name: PreferencesManager.preferencesChangedNotification,
                    object: nil
                )
                isApplyingCloudChanges = false
            }
        } else {
            isApplyingCloudChanges = false
        }
    }

    /// Returns whether it changed anything here.
    private func pull(_ key: SyncedKey, homeName: String, homeId: String) -> Bool {
        let cloudKey = "\(key.prefix)_\(homeName)"
        let localKey = "\(key.prefix)_\(homeId)"
        guard let cloudValue = cloudStore.object(forKey: cloudKey) else { return false }

        let current = defaults.object(forKey: localKey)
        guard var pulled = localValue(fromCloud: cloudValue, kind: key.kind, current: current) else { return false }

        let joins = key.joinsOnce && !hasJoined(key, homeId: homeId)
        if joins, let pulledIds = pulled as? [String], let currentIds = current as? [String] {
            pulled = pulledIds + currentIds.filter { !pulledIds.contains($0) }
        }
        markJoined(key, homeId: homeId)

        let changed = Self.comparable(pulled) != current.flatMap(Self.comparable)
        if changed {
            defaults.set(pulled, forKey: localKey)
            if key.prefix == "roomOrder" {
                PreferencesManager.shared.applyRoomOrderToMenuLayout()
            }
        }

        // What this Mac makes of it, so that items it doesn't know stay in
        // iCloud until the list is changed here. A joined list is new to iCloud.
        agreedValues[cloudKey] = joins
            ? Self.comparable(cloudValue)
            : self.cloudValue(of: key, homeId: homeId).flatMap(Self.comparable)
        return changed
    }

    // MARK: - Upload

    /// Sends what changed on this Mac since it last agreed with iCloud.
    func uploadChanges(afterRename: Bool = false) {
        guard let homeId = PreferencesManager.shared.currentHomeId,
              let homeName = PreferencesManager.shared.currentHomeName else {
            logger.info("Upload skipped – no current home selected yet")
            return
        }
        guard translator.hasData else {
            logger.info("Upload skipped – accessory data not loaded yet")
            return
        }
        // Never upload before this home's initial pull: a fresh install's
        // empty arrays would replace the cloud copies before reading them.
        guard pulledHomeIds.contains(homeId) else {
            logger.info("Upload skipped – waiting for initial pull of this home")
            return
        }

        let sent = SyncedKey.all.filter { upload($0, homeName: homeName, homeId: homeId, afterRename: afterRename) }
        cloudStore.synchronize()
        lastSyncTimestamp = Date()
        logger.info("Upload complete – sent \(sent.count) key(s)")
    }

    /// Returns whether it sent anything.
    private func upload(_ key: SyncedKey, homeName: String, homeId: String, afterRename: Bool) -> Bool {
        let cloudKey = "\(key.prefix)_\(homeName)"
        guard let value = cloudValue(of: key, homeId: homeId),
              let comparable = Self.comparable(value) else { return false }

        let inCloud = cloudStore.object(forKey: cloudKey).flatMap(Self.comparable)
        var agreed = agreedValues[cloudKey]
        // A pull reads old names as the new ones, so it already agreed. Not
        // when this Mac knows less than iCloud: that would drop the rest.
        if afterRename, let inCloud, Self.itemCount(comparable) >= Self.itemCount(inCloud) {
            agreed = inCloud
        }
        guard comparable != agreed else { return false }
        // Nothing here and nothing there: an empty list would clear another
        // Mac's that hasn't been sent yet.
        guard inCloud != nil || Self.itemCount(comparable) > 0 else { return false }

        cloudStore.set(value, forKey: cloudKey)
        agreedValues[cloudKey] = comparable
        markJoined(key, homeId: homeId)
        return true
    }

    // MARK: - Joining

    private func hasJoined(_ key: SyncedKey, homeId: String) -> Bool {
        defaults.bool(forKey: "\(Keys.joined)_\(key.prefix)_\(homeId)")
    }

    private func markJoined(_ key: SyncedKey, homeId: String) {
        guard key.joinsOnce else { return }
        defaults.set(true, forKey: "\(Keys.joined)_\(key.prefix)_\(homeId)")
    }

    // MARK: - Values

    /// This Mac's value in the cloud's names, or nil when it has none.
    private func cloudValue(of key: SyncedKey, homeId: String) -> Any? {
        let localKey = "\(key.prefix)_\(homeId)"
        if case .ids(let type) = key.kind {
            let ids = defaults.stringArray(forKey: localKey) ?? []
            let names = translator.translateIdsToStable(ids, type: type)
            return names.isEmpty && !ids.isEmpty ? nil : names
        }
        guard let data = defaults.data(forKey: localKey) else { return nil }
        switch key.kind {
        case .ids: return nil
        case .deviceGroups: return translator.translateDeviceGroupsToCloud(data)
        case .cameraOverlays: return translator.translateCameraOverlaysToCloud(data)
        case .shortcuts: return translator.translateShortcutsToCloud(data)
        case .itemValues: return translator.translateItemValuesToCloud(data)
        }
    }

    private func localValue(fromCloud value: Any, kind: SyncedKey.Kind, current: Any?) -> Any? {
        if case .ids(let type) = kind {
            guard let names = value as? [String] else { return nil }
            return translator.translateStableToIds(names, type: type, current: current as? [String] ?? [])
        }
        guard let data = value as? Data else { return nil }
        let current = current as? Data
        switch kind {
        case .ids: return nil
        case .deviceGroups: return translator.translateDeviceGroupsFromCloud(data, current: current)
        case .cameraOverlays: return translator.translateCameraOverlaysFromCloud(data, current: current)
        case .shortcuts: return translator.translateShortcutsFromCloud(data, current: current)
        case .itemValues: return translator.translateItemValuesFromCloud(data, current: current)
        }
    }

    /// JSON has no key order, so data is compared by what it holds.
    private static func comparable(_ value: Any) -> NSObject? {
        guard let data = value as? Data else { return value as? NSObject }
        return (try? JSONSerialization.jsonObject(with: data)) as? NSObject
    }

    /// Texts and numbers in a value, however deep.
    private static func itemCount(_ value: Any) -> Int {
        switch value {
        case let list as [Any]: return list.reduce(0) { $0 + itemCount($1) }
        case let dict as [String: Any]: return dict.values.reduce(0) { $0 + itemCount($1) }
        default: return 1
        }
    }
}
