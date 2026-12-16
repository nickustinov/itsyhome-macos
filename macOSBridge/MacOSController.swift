//
//  MacOSController.swift
//  macOSBridge
//
//  Main controller for the macOS menu bar
//

import Foundation
import AppKit
import Combine
import Network

final class StayOpenMenu: NSMenu {

    var isTrackingSuspended = false

    override func cancelTracking() {
        if isTrackingSuspended {
            return
        }
        super.cancelTracking()
    }
}

@objc(MacOSController)
public class MacOSController: NSObject, iOS2Mac, NSMenuDelegate, PlatformPickerDelegate, HAConnectDelegate, HASuccessDelegate, SmartHomePlatformDelegate, NetworkLocationManagerDelegate {

    // MARK: - Properties

    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let mainMenu = StayOpenMenu()
    var menuBuilder: MenuBuilder!
    var actionEngine: ActionEngine!
    var currentMenuData: MenuData?
    var menuIsOpen = false
    var needsRebuild = false

    /// Menu items indexed by the characteristic ids they display, rebuilt
    /// together with the menu. Value updates route through this instead of
    /// walking every submenu: with auto groups a device has rows in several
    /// places, and a full-tree walk per read response made opening the menu
    /// visibly stall on large homes.
    struct WeakMenuItemRef {
        weak var item: NSMenuItem?
    }
    var updatableItemIndex: [UUID: [WeakMenuItemRef]] = [:]
    /// Updatable items that expose no characteristic ids – always updated.
    var unindexedUpdatableItems: [WeakMenuItemRef] = []
    private var proStatusCancellable: AnyCancellable?
    var pinnedStatusItems: [String: PinnedStatusItem] = [:]
    private let cameraPanelManager = CameraPanelManager()
    private var platformPickerController: PlatformPickerWindowController?
    private var haConnectController: HAConnectWindowController?
    private var haSuccessController: HASuccessWindowController?
    private var homeAssistantPlatform: HomeAssistantPlatform?
    private var homeAssistantBridge: HomeAssistantBridge?
    private var lastErrorMessage: String?
    private var lastErrorTime: Date?
    private var networkMonitor: NWPathMonitor?
    private let localNetworkPermissionAlertGate = LocalNetworkPermissionAlertGate()
    private let reviewPrompter = ReviewPrompter()
    private var lastNetworkPathStatus: NWPath.Status?
    /// Coalesces unlock, wake and network-back signals into one HomeKit reload.
    private lazy var homeKitResumeRefresh = DebouncedAction(delay: 3) { [weak self] in
        self?.refreshHomeKitAfterResume()
    }
    /// One click in Settings can change several preferences, each posting its
    /// own notification; rebuilding the menu once covers them all.
    private lazy var preferenceUpdate = DebouncedAction(delay: 0) { [weak self] in
        self?.applyPreferences()
    }
    /// True through dark wakes too – only a full wake posts `didWake`.
    private var isSystemAsleep = false
    private var isConnectingToHA = false
    private var lastEntityCategoryFilter: String = UserDefaults.standard.string(forKey: "entityCategoryFilter") ?? "hideAll"
    private var lastMacSensorsSharing = false

    @objc public weak var iOSBridge: Mac2iOS?

    /// Returns the appropriate bridge based on the selected platform
    var activeBridge: Mac2iOS? {
        if PlatformManager.shared.selectedPlatform == .homeAssistant {
            return homeAssistantBridge
        }
        return iOSBridge
    }

    // MARK: - Initialization

    @objc public required override init() {
        super.init()
        StartupLogger.log("MacOSController init start")
        menuBuilder = MenuBuilder(bridge: nil)
        actionEngine = ActionEngine(bridge: nil)
        cameraPanelManager.delegate = self
        setupStatusItem()
        StartupLogger.log("Status item created")
        setupMenu()
        StartupLogger.log("Initial menu set up")
        setupNotifications()
        swizzleCatalystWindowOrdering()
        Task { @MainActor in
            _ = ProManager.shared
            MacSensorsManager.shared.refreshConfiguration()
        }
        StartupLogger.log("MacOSController init complete")

        startNetworkMonitor()
        setupNetworkAutoSwitch()

        // Show platform picker if needed
        if PlatformManager.shared.needsOnboarding {
            DispatchQueue.main.async { [weak self] in
                self?.showPlatformPicker()
            }
        }
    }

    private func showPlatformPicker() {
        platformPickerController = PlatformPickerWindowController()
        platformPickerController?.delegate = self
        platformPickerController?.showWindow(nil)
    }

    // MARK: - PlatformPickerDelegate

    func platformPickerDidSelectHomeKit() {
        StartupLogger.log("User selected HomeKit")
        PlatformManager.shared.selectHomeKit()
        platformPickerController = nil
        // Restart to initialize HomeKit (it was skipped at startup when platform was .none)
        restartApp()
    }

    private func restartApp() {
        let url = URL(fileURLWithPath: Bundle.main.resourcePath!)
        let path = url.deletingLastPathComponent().deletingLastPathComponent().absoluteString
        let task = Process()
        task.launchPath = "/usr/bin/open"
        task.arguments = ["-n", path]
        task.launch()
        NSApp.terminate(nil)
    }

    func platformPickerDidSelectHomeAssistant() {
        StartupLogger.log("User selected Home Assistant")
        platformPickerController = nil
        showHAConnectScreen()
    }

    private func showHAConnectScreen() {
        haConnectController = HAConnectWindowController()
        haConnectController?.delegate = self
        haConnectController?.showWindow(nil)
    }

    // MARK: - HAConnectDelegate

    func haConnectDidSucceed(serverURL: String, accessToken: String, deviceCount: Int, areaCount: Int) {
        StartupLogger.log("Home Assistant connection successful – \(deviceCount) devices, \(areaCount) areas")
        haConnectController = nil
        // Credentials are already saved, show success screen before finishing
        haSuccessController = HASuccessWindowController(deviceCount: deviceCount, areaCount: areaCount)
        haSuccessController?.delegate = self
        haSuccessController?.showWindow(nil)
    }

    // MARK: - HASuccessDelegate

    func haSuccessDidFinish() {
        haSuccessController = nil
        PlatformManager.shared.selectHomeAssistant()
        restartApp()
    }

    func haConnectDidCancel() {
        haConnectController = nil
        // Go back to platform picker
        showPlatformPicker()
    }

    private func setupNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(preferencesDidChange),
            name: PreferencesManager.preferencesChangedNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLocalCharacteristicChange(_:)),
            name: .characteristicDidChangeLocally,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleHomeAssistantCredentialsChanged),
            name: NSNotification.Name("HomeAssistantCredentialsChanged"),
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePlatformDidChange),
            name: .platformDidChange,
            object: nil
        )

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleSystemSleep),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleSystemWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )

        // A lock with only the display asleep never posts didWake, so watch
        // display wake and screen unlock as well.
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleScreenResume),
            name: NSWorkspace.screensDidWakeNotification,
            object: nil
        )
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleScreenResume),
            name: NSNotification.Name("com.apple.screenIsUnlocked"),
            object: nil
        )

        HotkeyManager.shared.onHotkeyTriggered = { [weak self] favouriteId in
            self?.handleHotkeyForFavourite(favouriteId)
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleMacSensorsStateChanged),
            name: MacSensorsManager.stateChangedNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppWillTerminate),
            name: NSApplication.willTerminateNotification,
            object: nil
        )

        // Re-check camera status and Mac sensors when Pro status changes
        Task { @MainActor in
            proStatusCancellable = ProManager.shared.$isPro
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.updateCameraStatusVisibility()
                    MacSensorsManager.shared.refreshConfiguration()
                }
        }

        // Connect to Home Assistant if already configured
        if PlatformManager.shared.selectedPlatform == .homeAssistant {
            if HAAuthManager.shared.isConfigured {
                connectToHomeAssistant()
            } else {
                // HA selected but not configured - open settings to configure
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    self?.openSettingsToHomeAssistant()
                }
            }
        }
    }

    /// Swizzle makeKeyAndOrderFront: on NSWindow so the hidden 1×1 Catalyst
    /// window is never ordered into the window list. Mission Control only shows
    /// ordered windows, so this prevents the phantom empty window when
    /// "Group windows by application" is enabled.
    private func swizzleCatalystWindowOrdering() {
        let original = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.makeKeyAndOrderFront(_:)))
        let replacement = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.itsyhome_makeKeyAndOrderFront(_:)))
        if let original, let replacement {
            method_exchangeImplementations(original, replacement)
        }
    }

    private func openSettingsToHomeAssistant() {
        openSettings(nil)
        SettingsWindowController.shared.open(.homeAssistant)
        // Focus the server URL field once the window is up
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            NotificationCenter.default.post(
                name: NSNotification.Name("HomeAssistantSectionFocusServerURL"),
                object: nil
            )
        }
    }

    @objc private func handleHomeAssistantCredentialsChanged() {
        if HAAuthManager.shared.isConfigured {
            connectToHomeAssistant()
        } else {
            localNetworkPermissionAlertGate.reset()
            disconnectFromHomeAssistant()
        }
    }

    @objc private func handlePlatformDidChange() {
        localNetworkPermissionAlertGate.reset()
        updateStatusItemIcon()
        setupMenu()  // Refresh menu for the new platform
    }

    @objc private func handleMacSensorsStateChanged() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let sharing = MacSensorsManager.shared.isSharing
            guard sharing != self.lastMacSensorsSharing else { return }
            self.lastMacSensorsSharing = sharing
            if self.menuIsOpen {
                self.needsRebuild = true
            } else if let data = self.currentMenuData {
                self.rebuildMenu(with: data)
            } else {
                self.setupMenu()
            }
        }
    }

    @objc private func handleAppWillTerminate() {
        Task { @MainActor in
            MacSensorsManager.shared.handleAppWillTerminate()
        }
    }

    @objc private func handleSystemSleep() {
        setSystemAsleep(true)
        Task { @MainActor in
            MacSensorsManager.shared.handleSystemWillSleep()
        }
    }

    private func setSystemAsleep(_ asleep: Bool) {
        isSystemAsleep = asleep
        iOSBridge?.setSystemAsleep?(asleep)
    }

    @objc private func handleSystemWake() {
        localNetworkPermissionAlertGate.reset()
        setSystemAsleep(false)
        Task { @MainActor in
            MacSensorsManager.shared.handleSystemDidWake()
        }
        handleResume()
        // Re-evaluate SSID after wake (WiFi may reconnect)
        if ProStatusCache.shared.isPro && PreferencesManager.shared.networkAutoSwitchEnabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard self != nil else { return }
                NetworkLocationManager.shared.reevaluateSSID()
            }
        }

        guard PlatformManager.shared.selectedPlatform == .homeAssistant else { return }
        guard HAAuthManager.shared.isConfigured else { return }
        guard homeAssistantPlatform?.isConnected != true else { return }

        StartupLogger.log("System woke from sleep – reconnecting to Home Assistant")
        disconnectFromHomeAssistant()
        connectToHomeAssistant()
    }

    @objc private func handleScreenResume() {
        setSystemAsleep(false)
        handleResume()
    }

    /// Unlock, wake and network return. The App Store may be reachable again
    /// as well, so Pro is checked once more if the last check didn't find it
    /// (#182).
    private func handleResume() {
        Task { @MainActor in ProManager.shared.recheckIfNotPro() }
        scheduleHomeKitResumeRefresh()
    }

    /// Without a home hub the Mac talks to its bridges directly, and after a
    /// lock or sleep HomeKit leaves those accessories unreachable until
    /// something asks it to re-check – until now only the menu's Refresh
    /// did, so every unlock left the menu greyed out (#178).
    private func scheduleHomeKitResumeRefresh() {
        guard PlatformManager.shared.selectedPlatform == .homeKit else { return }
        homeKitResumeRefresh.trigger()
    }

    private func refreshHomeKitAfterResume() {
        // The network can return in a dark wake; the full wake refreshes (#187).
        guard !isSystemAsleep else { return }
        // Rebuilding under an open menu reshuffles it – wait until it closes.
        guard !menuIsOpen else {
            homeKitResumeRefresh.trigger()
            return
        }
        StartupLogger.log("Screen unlocked, woke or network returned – refreshing HomeKit")
        iOSBridge?.reloadHomeKit()
    }

    private func startNetworkMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                guard let self else { return }
                // The first report is the launch state, not a change.
                let networkReturned = path.status == .satisfied
                    && self.lastNetworkPathStatus != nil
                    && self.lastNetworkPathStatus != .satisfied
                self.lastNetworkPathStatus = path.status
                if networkReturned {
                    self.handleResume()
                }

                guard PlatformManager.shared.selectedPlatform == .homeAssistant,
                      HAAuthManager.shared.isConfigured else {
                    self.localNetworkPermissionAlertGate.reset()
                    return
                }

                // Sleep/wake transitions briefly misreport the permission as
                // denied, so only alert once a denial outlasts the gate's grace
                // period; any other path update cancels it (#153).
                self.localNetworkPermissionAlertGate.update(status: path.status, reason: path.unsatisfiedReason) { [weak self] in
                    StartupLogger.error("Local network access denied by system policy")
                    self?.showError(message: String(localized: "alert.error.local_network_denied", defaultValue: "Itsyhome needs local network access to reach Home Assistant. Enable it in System Settings \u{2192} Privacy & Security \u{2192} Local Network.", bundle: .macOSBridge))
                }

                guard path.status == .satisfied else { return }
                guard self.homeAssistantPlatform?.isConnected != true else { return }
                guard !self.isConnectingToHA else { return }

                // Re-evaluate SSID when network changes
                if ProStatusCache.shared.isPro && PreferencesManager.shared.networkAutoSwitchEnabled {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                        NetworkLocationManager.shared.reevaluateSSID()
                    }
                }

                StartupLogger.log("Network became available – connecting to Home Assistant")
                self.disconnectFromHomeAssistant()
                self.connectToHomeAssistant()
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.nickustinov.itsyhome.networkMonitor"))
        networkMonitor = monitor
    }

    // MARK: - Network auto-switch

    private func setupNetworkAutoSwitch() {
        guard ProStatusCache.shared.isPro else { return }
        guard PreferencesManager.shared.networkAutoSwitchEnabled else { return }
        NetworkLocationManager.shared.delegate = self
        NetworkLocationManager.shared.startMonitoring()
        // Apply current SSID rule immediately
        if let ssid = NetworkLocationManager.shared.currentSSID {
            applySSIDRule(for: ssid)
        }
    }

    func networkLocationManager(_ manager: NetworkLocationManager, didChangeSSID ssid: String?) {
        guard let ssid else {
            // No network – clear HA overrides
            if PlatformManager.shared.selectedPlatform == .homeAssistant {
                HAAuthManager.shared.effectiveServerURLOverride = nil
                HAAuthManager.shared.effectiveAccessTokenOverride = nil
            }
            return
        }
        applySSIDRule(for: ssid)
    }

    private func applySSIDRule(for ssid: String) {
        let platform = PlatformManager.shared.selectedPlatform

        if platform == .homeKit {
            if let rule = PreferencesManager.shared.homeKitRule(for: ssid) {
                guard let currentHome = iOSBridge?.selectedHomeIdentifier else { return }
                let ruleHomeUUID = UUID(uuidString: rule.homeId)
                if currentHome != ruleHomeUUID {
                    StartupLogger.log("SSID '\(ssid)' matched – switching to home '\(rule.homeName)'")
                    if let uuid = ruleHomeUUID {
                        iOSBridge?.selectedHomeIdentifier = uuid
                    }
                }
            }
        } else if platform == .homeAssistant {
            if let rule = PreferencesManager.shared.haRule(for: ssid) {
                let newURL = URL(string: rule.serverURL)
                let currentOverride = HAAuthManager.shared.effectiveServerURLOverride
                let currentTokenOverride = HAAuthManager.shared.effectiveAccessTokenOverride
                if currentOverride != newURL || currentTokenOverride != rule.accessToken {
                    StartupLogger.log("SSID '\(ssid)' matched – switching HA server to '\(rule.serverURL)'")
                    HAAuthManager.shared.effectiveServerURLOverride = newURL
                    HAAuthManager.shared.effectiveAccessTokenOverride = rule.accessToken
                    reconnectHomeAssistant()
                }
            } else {
                // No rule for this SSID – clear overrides (use defaults)
                if HAAuthManager.shared.effectiveServerURLOverride != nil || HAAuthManager.shared.effectiveAccessTokenOverride != nil {
                    StartupLogger.log("SSID '\(ssid)' has no rule – reverting to default HA server")
                    HAAuthManager.shared.effectiveServerURLOverride = nil
                    HAAuthManager.shared.effectiveAccessTokenOverride = nil
                    reconnectHomeAssistant()
                }
            }
        }
    }

    private func reconnectHomeAssistant() {
        guard HAAuthManager.shared.isConfigured else { return }
        disconnectFromHomeAssistant()
        connectToHomeAssistant()
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
        networkMonitor?.cancel()
    }

    private func connectToHomeAssistant() {
        guard PlatformManager.shared.selectedPlatform == .homeAssistant else { return }
        guard HAAuthManager.shared.isConfigured else { return }

        StartupLogger.log("Connecting to Home Assistant...")
        isConnectingToHA = true

        if homeAssistantPlatform == nil {
            homeAssistantPlatform = HomeAssistantPlatform()
            homeAssistantPlatform?.delegate = self
            homeAssistantBridge = HomeAssistantBridge(platform: homeAssistantPlatform!)
        }

        // Update ActionEngine bridge immediately so CLI/webhook commands
        // work as soon as the connection is established, not only after
        // the first rebuildMenu call with new data.
        actionEngine.bridge = homeAssistantBridge

        Task {
            do {
                try await homeAssistantPlatform?.connect()
                StartupLogger.log("Connected to Home Assistant")
                await MainActor.run {
                    isConnectingToHA = false
                    MacSensorsManager.shared.retryHomeAssistantSync()
                }
            } catch {
                StartupLogger.error("Failed to connect to Home Assistant: \(error)")
                await MainActor.run {
                    isConnectingToHA = false
                    MacSensorsManager.shared.retryHomeAssistantSync()
                }
                // Errors are already logged above – no popup needed, the app auto-reconnects
            }
        }
    }

    private func disconnectFromHomeAssistant() {
        homeAssistantPlatform?.disconnect()
        homeAssistantPlatform = nil
        homeAssistantBridge = nil
        StartupLogger.log("Disconnected from Home Assistant")
    }

    // MARK: - SmartHomePlatformDelegate

    public func platformDidUpdateMenuData(_ platform: SmartHomePlatform, jsonString: String) {
        StartupLogger.log("Received menu data from \(platform.platformType) (\(jsonString.count) chars)")
        // Bypass the HomeKit check - this is from Home Assistant
        processMenuJSON(jsonString)
    }

    public func platformDidUpdateCharacteristic(_ platform: SmartHomePlatform, identifier: UUID, value: Any) {
        updateCharacteristic(identifier: identifier, value: value)
    }

    public func platformDidUpdateReachability(_ platform: SmartHomePlatform, accessoryIdentifier: UUID, isReachable: Bool) {
        setReachability(accessoryIdentifier: accessoryIdentifier, isReachable: isReachable)
    }

    public func platformDidEncounterError(_ platform: SmartHomePlatform, message: String) {
        // Route alarm code errors to the security panel UI
        let lower = message.lowercased()
        if lower.contains("alarm") && lower.contains("code") {
            NotificationCenter.default.post(name: .alarmCommandFailed, object: nil, userInfo: ["message": message])
            return
        }

        // Log only – never show popups for runtime HA errors.
        // Connection issues auto-recover, and modal alerts on wake are disruptive.
        StartupLogger.error("Home Assistant error (suppressed popup): \(message)")
    }

    public func platformDidDisconnect(_ platform: SmartHomePlatform) {
        // Reset menu to loading state without showing a popup
        DispatchQueue.main.async { [weak self] in
            self?.currentMenuData = nil
            self?.setupMenu()  // This will show "Loading Home Assistant..."
        }
    }

    public func platformDidReceiveDoorbellEvent(_ platform: SmartHomePlatform, cameraIdentifier: UUID) {
        showCameraPanelForDoorbell(cameraIdentifier: cameraIdentifier)
    }

    public func platformDidReceiveMotionEvent(_ platform: SmartHomePlatform, cameraIdentifier: UUID) {
        showCameraPanelForMotion(cameraIdentifier: cameraIdentifier)
    }

    // MARK: - Platform-agnostic action helpers

    func executeScene(identifier: UUID) {
        if PlatformManager.shared.selectedPlatform == .homeAssistant {
            homeAssistantPlatform?.executeScene(identifier: identifier)
        } else {
            iOSBridge?.executeScene(identifier: identifier)
        }
    }

    func readCharacteristic(identifier: UUID) {
        if PlatformManager.shared.selectedPlatform == .homeAssistant {
            homeAssistantPlatform?.readCharacteristic(identifier: identifier)
        } else {
            iOSBridge?.readCharacteristic(identifier: identifier)
        }
    }

    func writeCharacteristic(identifier: UUID, value: Any) {
        if PlatformManager.shared.selectedPlatform == .homeAssistant {
            homeAssistantPlatform?.writeCharacteristic(identifier: identifier, value: value)
        } else {
            iOSBridge?.writeCharacteristic(identifier: identifier, value: value)
        }
    }

    func getCharacteristicValue(identifier: UUID) -> Any? {
        if PlatformManager.shared.selectedPlatform == .homeAssistant {
            return homeAssistantPlatform?.getCharacteristicValue(identifier: identifier)
        } else {
            return iOSBridge?.getCharacteristicValue(identifier: identifier)
        }
    }

    private func updateCameraStatusVisibility() {
        guard let data = currentMenuData else { return }
        let camerasEnabled = PreferencesManager.shared.camerasEnabled
        let isPro = ProStatusCache.shared.isPro
        let shouldShow = data.hasCameras && camerasEnabled && isPro
        cameraPanelManager.setupCameraStatusItem(hasCameras: shouldShow)
    }

    @objc private func handleLocalCharacteristicChange(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let characteristicId = userInfo["characteristicId"] as? UUID,
              let value = userInfo["value"] else {
            return
        }
        updateMenuItems(for: characteristicId, value: value, isLocalChange: true)
        reviewPrompter.userChangedSomething()
    }

    @objc private func preferencesDidChange() {
        preferenceUpdate.trigger()
    }

    private func applyPreferences() {
        // Update network auto-switch monitoring (Pro only)
        if ProStatusCache.shared.isPro && PreferencesManager.shared.networkAutoSwitchEnabled {
            NetworkLocationManager.shared.delegate = self
            if NetworkLocationManager.shared.hasLocationPermission {
                NetworkLocationManager.shared.startMonitoring()
            }
        } else {
            NetworkLocationManager.shared.stopMonitoring()
        }

        // Reload HA data if entity category filter changed
        let currentFilter = PreferencesManager.shared.entityCategoryFilter
        if currentFilter != lastEntityCategoryFilter {
            lastEntityCategoryFilter = currentFilter
            if PlatformManager.shared.selectedPlatform == .homeAssistant {
                homeAssistantPlatform?.reloadData()
            }
        }

        // Update camera status item visibility
        if let data = currentMenuData {
            let camerasEnabled = PreferencesManager.shared.camerasEnabled
            let shouldShow = data.hasCameras && camerasEnabled && ProStatusCache.shared.isPro
            if !shouldShow {
                cameraPanelManager.dismissCameraPanel()
            }
            cameraPanelManager.setupCameraStatusItem(hasCameras: shouldShow)
        }

        // Update pinned status items
        syncPinnedStatusItems()

        if menuIsOpen {
            needsRebuild = true
            return
        }
        if let data = currentMenuData {
            rebuildMenu(with: data)
        }
        HotkeyManager.shared.registerShortcuts()
    }

    private func setupStatusItem() {
        statusItem.autosaveName = "com.itsyhome.main"
        updateStatusItemIcon()
        statusItem.menu = mainMenu
        mainMenu.delegate = self
    }

    private func updateStatusItemIcon() {
        guard let button = statusItem.button else { return }
        let pluginBundle = Bundle(for: MacOSController.self)

        // Use HA icon when Home Assistant is selected, otherwise use HomeKit icon
        let iconName = PlatformManager.shared.selectedPlatform == .homeAssistant ? "HAMenuBarIcon" : "MenuBarIcon"

        if let icon = pluginBundle.image(forResource: iconName) {
            icon.isTemplate = true
            button.image = icon
        } else {
            button.image = PhosphorIcon.fill("house")
        }
    }

    private func setupMenu() {
        mainMenu.removeAllItems()

        let loadingText: String
        switch PlatformManager.shared.selectedPlatform {
        case .homeAssistant:
            loadingText = String(localized: "menu.loading.home_assistant", defaultValue: "Connecting to Home Assistant...", bundle: .macOSBridge)
        case .homeKit:
            loadingText = String(localized: "menu.loading.homekit", defaultValue: "Loading HomeKit...", bundle: .macOSBridge)
        case .none:
            loadingText = String(localized: "menu.loading.select_platform", defaultValue: "Select a platform in Settings...", bundle: .macOSBridge)
        }

        let loadingItem = NSMenuItem(title: loadingText, action: nil, keyEquivalent: "")
        loadingItem.isEnabled = false
        mainMenu.addItem(loadingItem)

        mainMenu.addItem(NSMenuItem.separator())
        addFooterItems(disableSettings: PlatformManager.shared.needsOnboarding)
    }

    // MARK: - iOS2Mac Protocol

    @objc public func reloadMenuWithJSON(_ jsonString: String) {
        // This method is called by HomeKit via iOS2Mac protocol
        // Ignore HomeKit data if Home Assistant is selected
        if PlatformManager.shared.selectedPlatform == .homeAssistant {
            StartupLogger.log("Ignoring HomeKit JSON (\(jsonString.count) chars) - Home Assistant is selected")
            return
        }

        StartupLogger.log("Received HomeKit JSON (\(jsonString.count) chars)")
        processMenuJSON(jsonString)
    }

    /// Process menu JSON from either HomeKit or Home Assistant
    private func processMenuJSON(_ jsonString: String) {
        guard let jsonData = jsonString.data(using: .utf8) else {
            StartupLogger.error("Failed to convert JSON string to data")
            return
        }

        do {
            let menuData = try JSONDecoder().decode(MenuData.self, from: jsonData)
            StartupLogger.log("Decoded: \(menuData.homes.count) homes, \(menuData.rooms.count) rooms, \(menuData.accessories.count) accessories, \(menuData.scenes.count) scenes")
            DispatchQueue.main.async {
                self.rebuildMenu(with: menuData)
                SettingsWindowController.shared.updateAccessories(with: menuData)
            }
        } catch let decodingError as DecodingError {
            switch decodingError {
            case .keyNotFound(let key, let context):
                StartupLogger.error("Key '\(key.stringValue)' not found: \(context.debugDescription)")
            case .typeMismatch(let type, let context):
                StartupLogger.error("Type mismatch for \(type): \(context.debugDescription)")
            case .valueNotFound(let type, let context):
                StartupLogger.error("Value not found for \(type): \(context.debugDescription)")
            case .dataCorrupted(let context):
                StartupLogger.error("Data corrupted: \(context.debugDescription)")
            @unknown default:
                StartupLogger.error("Unknown decoding error: \(decodingError)")
            }
        } catch {
            StartupLogger.error("Failed to decode menu JSON: \(error)")
        }
    }

    @objc public func updateCharacteristic(identifier: UUID, value: Any) {
        DispatchQueue.main.async {
            self.updateMenuItems(for: identifier, value: value, isLocalChange: false)
        }
    }

    @objc public func setReachability(accessoryIdentifier: UUID, isReachable: Bool) {
        DispatchQueue.main.async {
            self.updateAccessoryReachability(accessoryIdentifier, isReachable: isReachable)
        }
    }

    @objc public func showError(message: String) {
        StartupLogger.error("showError called: \(message)")

        // Rate-limit: don't show same error again within 60 seconds
        let now = Date()
        if let lastMsg = lastErrorMessage, let lastTime = lastErrorTime,
           lastMsg == message, now.timeIntervalSince(lastTime) < 60 {
            return
        }
        lastErrorMessage = message
        lastErrorTime = now

        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = String(localized: "alert.error.title", defaultValue: "Itsyhome error", bundle: .macOSBridge)
            alert.informativeText = message
            alert.alertStyle = .warning
            alert.addButton(withTitle: String(localized: "common.ok", defaultValue: "OK", bundle: .macOSBridge))
            alert.runModal()
        }
    }

    @objc public func executeCommand(_ command: String) -> Bool {
        guard ProStatusCache.shared.isPro else {
            DispatchQueue.main.async {
                self.showProRequiredAlert()
            }
            return false
        }

        switch ActionParser.parse(command) {
        case .success(let parsed):
            let result = actionEngine.execute(target: parsed.target, action: parsed.action)
            return result == .success
        case .failure:
            return false
        }
    }

    @objc public func configureCameraPanel() {
        // No longer used — macOS side polls instead
    }

    @objc public func resizeCameraPanel(width: CGFloat, height: CGFloat, aspectRatio: CGFloat, isStream: Bool, animated: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.cameraPanelManager.resizeCameraPanel(width: width, height: height, aspectRatio: aspectRatio, isStream: isStream, animated: animated)
        }
    }

    @objc public func setCameraPanelPinned(_ pinned: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.cameraPanelManager.setCameraPinned(pinned)
        }
    }

    @objc public func setCameraGridPinned(_ pinned: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.cameraPanelManager.setGridPinned(pinned)
        }
    }

    @objc public var isCameraGridPoppedOut: Bool {
        cameraPanelManager.isPoppedOut
    }

    @objc public func notifyStreamStarted(cameraIdentifier: UUID) {
        DispatchQueue.main.async { [weak self] in
            self?.cameraPanelManager.setActiveCameraId(cameraIdentifier)
        }
    }

    @objc public func dismissCameraPanel() {
        DispatchQueue.main.async { [weak self] in
            self?.cameraPanelManager.dismissCameraPanel()
        }
    }

    @objc public func showCameraPanelForDoorbell(cameraIdentifier: UUID) {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  ProStatusCache.shared.isPro,
                  PreferencesManager.shared.camerasEnabled,
                  PreferencesManager.shared.doorbellNotifications else { return }

            if PreferencesManager.shared.doorbellSound {
                NSSound(named: "Glass")?.play()
            }

            self.notifyAutoOpenCamera(cameraIdentifier)
            self.cameraPanelManager.showForAutoOpen(cameraId: cameraIdentifier)
        }
    }

    private var lastMotionTriggerTimes: [UUID: Date] = [:]
    private let motionCooldown: TimeInterval = 60

    @objc public func showCameraPanelForMotion(cameraIdentifier: UUID) {
        DispatchQueue.main.async { [weak self] in
            let isPro = ProStatusCache.shared.isPro
            let camerasOn = PreferencesManager.shared.camerasEnabled
            let motionOn = PreferencesManager.shared.isMotionOpenEnabled(for: cameraIdentifier.uuidString)
            NSLog("[Motion] showCameraPanelForMotion camera=%@ isPro=%d camerasEnabled=%d motionEnabled=%d", cameraIdentifier.uuidString, isPro ? 1 : 0, camerasOn ? 1 : 0, motionOn ? 1 : 0)
            guard let self, isPro, camerasOn, motionOn else { return }

            // Cooldown: don't re-trigger if recently opened for this camera
            let now = Date()
            if let lastTrigger = self.lastMotionTriggerTimes[cameraIdentifier],
               now.timeIntervalSince(lastTrigger) < self.motionCooldown {
                return
            }
            self.lastMotionTriggerTimes[cameraIdentifier] = now

            self.notifyAutoOpenCamera(cameraIdentifier)
            self.cameraPanelManager.showForAutoOpen(cameraId: cameraIdentifier)
        }
    }

    /// Notify CameraViewController which camera to auto-stream
    private func notifyAutoOpenCamera(_ cameraIdentifier: UUID) {
        NotificationCenter.default.post(
            name: .autoOpenCamera,
            object: nil,
            userInfo: ["cameraIdentifier": cameraIdentifier]
        )
    }

    private func showProRequiredAlert() {
        let alert = NSAlert()
        alert.messageText = String(localized: "alert.pro_required.title", defaultValue: "Itsyhome Pro required", bundle: .macOSBridge)
        alert.informativeText = String(localized: "alert.pro_required.deeplinks_message", defaultValue: "Deeplinks are a Pro feature. Upgrade to Itsyhome Pro to control your devices from Shortcuts, Alfred, and other automation tools.", bundle: .macOSBridge)
        alert.alertStyle = .informational
        alert.addButton(withTitle: String(localized: "common.upgrade", defaultValue: "Upgrade", bundle: .macOSBridge))
        alert.addButton(withTitle: String(localized: "common.later", defaultValue: "Later", bundle: .macOSBridge))

        if alert.runModal() == .alertFirstButtonReturn {
            // General has the Pro purchase options
            openSettings(nil)
            SettingsWindowController.shared.open(.general)
        }
    }

    // MARK: - Menu Building

    /// currentMenuData with the user's own names, for anything on screen.
    var shownMenuData: MenuData? {
        currentMenuData?.renaming(PreferencesManager.shared.customNames)
    }

    func rebuildMenu(with data: MenuData) {
        StartupLogger.log("rebuildMenu start — \(data.rooms.count) rooms, \(data.accessories.count) accessories, \(data.scenes.count) scenes")
        currentMenuData = data
        mainMenu.removeAllItems()

        PreferencesManager.shared.currentHomeId = data.selectedHomeId
        PreferencesManager.shared.currentHomeName = data.homes.first(where: { $0.uniqueIdentifier == data.selectedHomeId })?.name
        CloudSyncManager.shared.updateMenuData(data)
        PreferencesManager.shared.moveFavouriteGroupShortcuts()
        HotkeyManager.shared.registerShortcuts()

        menuBuilder.bridge = activeBridge
        let shownData = data.renaming(PreferencesManager.shared.customNames)

        // Load persisted history BEFORE building the menu so each sensor row can
        // build its history submenu from loaded data. Otherwise rarely-changing
        // rows (contact/motion) stay empty until they next change, while temps
        // repopulate via their stream. See SensorStateMenuItem.refreshHistory.
        HistoryStore.shared.configure(
            homeId: data.selectedHomeId ?? "default",
            registry: SensorHistoryRegistry.build(from: shownData)
        )

        StartupLogger.log("Building menu items...")
        menuBuilder.buildMenu(into: mainMenu, with: shownData)
        StartupLogger.log("Menu items built — \(mainMenu.items.count) items")

        actionEngine.bridge = activeBridge
        actionEngine.updateMenuData(data)
        actionEngine.onCharacteristicWrite = { [weak self] characteristicId, value in
            self?.updateMenuItems(for: characteristicId, value: value, isLocalChange: true)
        }

        WebhookServer.shared.configure(actionEngine: actionEngine)
        WebhookServer.shared.rebuildCharacteristicIndex(from: data)

        // Publish the virtual HAP bridge if the user enabled it (idempotent).
        VirtualBridgeService.shared.startIfEnabled()

        // Rules engine: give it a way to read current characteristic values, then
        // start it (idempotent once running).
        AutomationEngine.shared.valueProvider = { [weak self] id in self?.getCharacteristicValue(identifier: id) }
        AutomationEngine.shared.startIfEnabled()
        let camerasEnabled = PreferencesManager.shared.camerasEnabled
        let isPro = ProStatusCache.shared.isPro
        let shouldShow = data.hasCameras && camerasEnabled && isPro
        cameraPanelManager.setupCameraStatusItem(hasCameras: shouldShow)

        // Broadcast camera data for CameraViewController (HA mode)
        NSLog("[CameraDebug] MacOSController: platform=%@ cameras=%d hasCameras=%d camerasEnabled=%d isPro=%d shouldShow=%d",
              PlatformManager.shared.selectedPlatform == .homeAssistant ? "HA" : "HK",
              data.cameras.count, data.hasCameras ? 1 : 0, camerasEnabled ? 1 : 0, isPro ? 1 : 0, shouldShow ? 1 : 0)
        if PlatformManager.shared.selectedPlatform == .homeAssistant && !data.cameras.isEmpty {
            NSLog("[CameraDebug] MacOSController: posting HACameraDataUpdated with %d cameras", data.cameras.count)

            // Encode as JSON — CameraData is compiled into separate modules so direct type casting won't work
            if let camerasJSON = try? JSONEncoder().encode(shownData.cameras),
               let menuDataJSON = try? JSONEncoder().encode(shownData) {
                NotificationCenter.default.post(
                    name: NSNotification.Name("HACameraDataUpdated"),
                    object: nil,
                    userInfo: ["camerasJSON": camerasJSON, "menuDataJSON": menuDataJSON]
                )
            }
        }

        // Update pinned status items
        StartupLogger.log("Syncing pinned status items...")
        syncPinnedStatusItems()
        StartupLogger.log("Pinned items synced — \(pinnedStatusItems.count) items")

        mainMenu.addItem(NSMenuItem.separator())
        addFooterItems()

        rebuildUpdatableItemIndex()
        // HomeKit can report its homes again in a dark wake, and nobody sees
        // the menu then; the full wake refreshes it (#187).
        if !isSystemAsleep {
            refreshCharacteristics()
        }
        StartupLogger.log("rebuildMenu complete")
    }

    private func addFooterItems(disableSettings: Bool = false) {
        let isSharingMacStatus = MainActor.assumeIsolated { MacSensorsManager.shared.isSharing }
        lastMacSensorsSharing = isSharingMacStatus
        if isSharingMacStatus {
            let sharingIcon = PhosphorIcon.fill("laptop")
            let sharingItem = menuBuilder.createActionItem(
                title: String(localized: "menu.sharing_mac_status", defaultValue: "Sharing Mac status with your home", bundle: .macOSBridge),
                icon: sharingIcon
            ) {
                Task { @MainActor in
                    MacSensorsManager.shared.setSharing(false)
                }
            }
            sharingItem.toolTip = String(localized: "menu.sharing_mac_status.stop_tooltip", defaultValue: "Click to stop sharing sensors. Turn it on again in Settings → Sensors.", bundle: .macOSBridge)
            mainMenu.addItem(sharingItem)
            mainMenu.addItem(NSMenuItem.separator())
        }

        if let data = currentMenuData, data.homes.count > 1 {
            addHomeSelector(homes: data.homes, selectedId: data.selectedHomeId)
        }

        let settingsIcon = PhosphorIcon.regular("gear")
        let settingsItem = menuBuilder.createActionItem(title: String(localized: "menu.settings", defaultValue: "Settings...", bundle: .macOSBridge), icon: settingsIcon) { [weak self] in
            self?.openSettings(nil)
        }
        if disableSettings {
            settingsItem.isEnabled = false
            if let view = settingsItem.view as? HighlightingMenuItemView {
                view.onAction = nil
                view.alphaValue = 0.4
            }
        }
        mainMenu.addItem(settingsItem)

        mainMenu.addItem(NSMenuItem.separator())

        if PlatformManager.shared.selectedPlatform == .homeAssistant,
           HAAuthManager.shared.effectiveServerURL != nil {
            let openIcon = PhosphorIcon.regular("arrow-square-out")
            mainMenu.addItem(menuBuilder.createActionItem(title: String(localized: "menu.open_home_assistant", defaultValue: "Open Home Assistant", bundle: .macOSBridge), icon: openIcon) {
                // Read on click: network auto-switch can change the server.
                guard let serverURL = HAAuthManager.shared.effectiveServerURL else { return }
                NSWorkspace.shared.open(HAURLValidator.webURL(for: serverURL))
            })
        }

        let refreshIcon = PhosphorIcon.regular("arrows-clockwise")
        let refreshItem = menuBuilder.createActionItem(title: String(localized: "menu.refresh", defaultValue: "Refresh", bundle: .macOSBridge), icon: refreshIcon) { [weak self] in
            self?.refreshHomeKit(nil)
        }
        mainMenu.addItem(refreshItem)

        let quitItem = menuBuilder.createActionItem(title: String(localized: "menu.quit", defaultValue: "Quit", bundle: .macOSBridge), icon: nil) { [weak self] in
            self?.quit(nil)
        }
        mainMenu.addItem(quitItem)
    }

    private func addHomeSelector(homes: [HomeData], selectedId: String?) {
        let homeIcon = PhosphorIcon.regular("house")
        let homeItem = menuBuilder.createSubmenuItem(title: String(localized: "menu.home", defaultValue: "Home", bundle: .macOSBridge), icon: homeIcon)

        let submenu = StayOpenMenu()
        for home in homes {
            let isSelected = home.uniqueIdentifier == selectedId
            let icon: NSImage? = isSelected ? PhosphorIcon.check : PhosphorIcon.icon("house", filled: home.isPrimary)
            let item = menuBuilder.createActionItem(title: home.name, icon: icon) { [weak self] in
                if let uuid = UUID(uuidString: home.uniqueIdentifier) {
                    SettingsWindowController.shared.close()
                    self?.iOSBridge?.selectedHomeIdentifier = uuid
                }
            }
            submenu.addItem(item)
        }
        homeItem.submenu = submenu
        mainMenu.addItem(homeItem)
    }

    // MARK: - Actions

    @objc private func selectHome(_ sender: NSMenuItem) {
        if let uuidString = sender.representedObject as? String, let uuid = UUID(uuidString: uuidString) {
            SettingsWindowController.shared.close()
            iOSBridge?.selectedHomeIdentifier = uuid
        }
    }

    @objc private func openSettings(_ sender: Any?) {
        // The pinned grid is a window of its own – it stays
        if !cameraPanelManager.isPoppedOut {
            cameraPanelManager.dismissCameraPanel()
        }
        SettingsWindowController.shared.homeKitBridge = iOSBridge
        if let data = currentMenuData {
            SettingsWindowController.shared.configure(with: data)
        }
        SettingsWindowController.shared.showWindow(nil)
    }

    @objc private func refreshHomeKit(_ sender: Any?) {
        if PlatformManager.shared.selectedPlatform == .homeAssistant {
            // Reconnect if disconnected, otherwise just reload
            if homeAssistantPlatform?.isConnected == true {
                homeAssistantPlatform?.reloadData()
            } else {
                connectToHomeAssistant()
            }
        } else {
            iOSBridge?.reloadHomeKit()
        }
    }

    @objc private func quit(_ sender: Any?) {
        // Never terminate synchronously from inside the status-item menu's
        // tracking session: cancelTracking() is only serviced on a later
        // run-loop pass, and a process dying mid-tracking leaves the Dock's
        // auto-hide suppression stuck until the WindowServer resets. The main
        // queue isn't drained in the event-tracking run-loop mode, so this
        // block runs exactly after the menu has unwound.
        DispatchQueue.main.async { [weak self] in
            // Orderly teardown of WindowServer-registered state: the camera
            // panel's pop-up/floating window and its global event monitors.
            self?.cameraPanelManager.dismissCameraPanel()
            NSApplication.shared.terminate(nil)
        }
    }

    // MARK: - NSMenuDelegate

    public func menuWillOpen(_ menu: NSMenu) {
        if menu == mainMenu {
            menuIsOpen = true
            reviewPrompter.menuWillOpen()
            if cameraPanelManager.isPanelVisible && !cameraPanelManager.isPinned {
                cameraPanelManager.dismissCameraPanel()
            }
            // Close any open thermostat popovers
            NotificationCenter.default.post(name: PinnedStatusItem.closeAllPanelsNotification, object: nil)
            refreshCharacteristics()
        }
    }

    public func menuDidClose(_ menu: NSMenu) {
        if menu == mainMenu {
            menuIsOpen = false
            if needsRebuild {
                needsRebuild = false
                if let data = currentMenuData {
                    rebuildMenu(with: data)
                }
                HotkeyManager.shared.registerShortcuts()
            }
            reviewPrompter.menuDidClose()
        }
    }
}

// MARK: - PinnedStatusItemDelegate

extension MacOSController: PinnedStatusItemDelegate {
    func pinnedStatusItemNeedsMenuBuilder(_ item: PinnedStatusItem) -> MenuBuilder? {
        return menuBuilder
    }

    func pinnedStatusItemNeedsMenuData(_ item: PinnedStatusItem) -> MenuData? {
        return shownMenuData
    }

    func pinnedStatusItem(_ item: PinnedStatusItem, readCharacteristic characteristicId: UUID) {
        readCharacteristic(identifier: characteristicId)
    }

    func pinnedStatusItem(_ item: PinnedStatusItem, getCachedValue characteristicId: UUID) -> Any? {
        return getCharacteristicValue(identifier: characteristicId)
    }
}

// MARK: - CameraPanelManagerDelegate

extension MacOSController: CameraPanelManagerDelegate {
    func cameraPanelManagerOpenCameraWindow(_ manager: CameraPanelManager) {
        activeBridge?.openCameraWindow()
    }

    func cameraPanelManagerSetCameraWindowHidden(_ manager: CameraPanelManager, hidden: Bool) {
        activeBridge?.setCameraWindowHidden(hidden)
    }
}

// MARK: - Swizzled window ordering

extension NSWindow {
    @objc func itsyhome_makeKeyAndOrderFront(_ sender: Any?) {
        // Block the hidden 1×1 Catalyst window from being ordered unless
        // explicitly allowed (e.g. during a StoreKit purchase).
        if frame.size.width <= 1 || frame.size.height <= 1 {
            let allowed = MainActor.assumeIsolated { CatalystWindowGate.allowOrdering }
            if !allowed { return }
        }
        // Calls through to the original (swapped) implementation
        itsyhome_makeKeyAndOrderFront(sender)
    }
}
