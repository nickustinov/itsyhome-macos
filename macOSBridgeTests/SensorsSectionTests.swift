//
//  SensorsSectionTests.swift
//  macOSBridgeTests
//
//  Settings → Sensors: one switch for everything this Mac shares
//

import XCTest
@testable import macOSBridge

/// Pro, HomeKit and sharing on, with no sensor picked.
class SensorsTestCase: XCTestCase {

    let prefs = PreferencesManager.shared
    private let keys = [
        "virtualBridgeEnabled", "macSensorMicrophoneEnabled", "macSensorCameraEnabled", "macSensorActiveEnabled",
        "macSensorExcludedApps", "macSensorsConsentGiven"
    ]
    private var savedValues: [String: Any] = [:]
    private var savedPlatform = SelectedPlatform.none
    private var wasPro = false

    override func setUp() {
        super.setUp()
        wasPro = ProStatusCache.shared.isPro
        ProStatusCache.shared.isPro = true
        savedPlatform = PlatformManager.shared.selectedPlatform
        PlatformManager.shared.selectedPlatform = .homeKit
        for key in keys {
            savedValues[key] = UserDefaults.standard.object(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        }
        prefs.sensorSharingEnabled = true
    }

    override func tearDown() {
        for key in keys {
            UserDefaults.standard.set(savedValues[key], forKey: key)
        }
        savedValues = [:]
        PlatformManager.shared.selectedPlatform = savedPlatform
        ProStatusCache.shared.isPro = wasPro
        super.tearDown()
    }
}

final class SensorsSectionTests: SensorsTestCase {

    // MARK: - The switch

    func testNothingIsSharedByDefault() {
        UserDefaults.standard.removeObject(forKey: "virtualBridgeEnabled")

        XCTAssertFalse(prefs.sensorSharingEnabled)
        XCTAssertTrue(prefs.chosenMacSensors.isEmpty)
    }

    /// People who had the HomeKit bridge on keep sharing.
    func testTheSwitchIsTheHomeKitBridgesSetting() {
        UserDefaults.standard.set(true, forKey: "virtualBridgeEnabled")
        XCTAssertEqual(SensorsSection().mainSwitch.state, .on)

        UserDefaults.standard.set(false, forKey: "virtualBridgeEnabled")
        XCTAssertEqual(SensorsSection().mainSwitch.state, .off)
    }

    func testOffStopsEverySensorAndKeepsThePicks() {
        prefs.setMacSensorChosen(.camera, true)
        prefs.setMacSensorChosen(.active, true)
        XCTAssertEqual(prefs.enabledMacSensors, [.camera, .active])

        prefs.sensorSharingEnabled = false
        XCTAssertTrue(prefs.enabledMacSensors.isEmpty)
        XCTAssertEqual(prefs.chosenMacSensors, [.camera, .active])
    }

    /// The menu's "Sharing Mac status" is the same switch.
    @MainActor
    func testStoppingFromTheMenuTurnsOffTheSwitchAndKeepsThePicks() {
        prefs.setMacSensorChosen(.camera, true)
        MacSensorsManager.shared.setSharing(false)

        XCTAssertFalse(MacSensorsManager.shared.isSharing)
        XCTAssertEqual(SensorsSection().mainSwitch.state, .off)
        XCTAssertEqual(prefs.chosenMacSensors, [.camera])
    }

    // MARK: - What shows

    /// As on the other pages: one can see what the switch is for.
    func testEverythingStaysWhileSharingIsOff() {
        prefs.setMacSensorChosen(.camera, true)
        prefs.sensorSharingEnabled = false
        let section = SensorsSection()

        XCTAssertTrue(section.parts.allSatisfy { !$0.isHidden })
        XCTAssertNil(section.status.action)
        XCTAssertEqual(section.status.color, .secondaryLabelColor)
    }

    func testTheSwitchNeedsPro() {
        ProStatusCache.shared.isPro = false

        XCTAssertFalse(SensorsSection().mainSwitch.isEnabled)
    }

    /// Virtual sensors and their automations need Apple Home.
    func testHomeAssistantHasOnlyTheMacsSensors() {
        XCTAssertEqual(SensorsSection().parts.count, 3)

        PlatformManager.shared.selectedPlatform = .homeAssistant
        let parts = SensorsSection().parts
        XCTAssertEqual(parts.count, 1)
        XCTAssertTrue(parts.first is MacSensorsSection)
    }

    // MARK: - Status

    func testTheStatusAsksForASensorWhenThereIsNothingToShare() {
        let section = SensorsSection()

        XCTAssertFalse(section.statusLabel.stringValue.isEmpty)
        XCTAssertTrue(section.actionButton.isHidden)
    }

    /// A bridge that should run and doesn't is never called "starting".
    func testAStoppedBridgeOffersToTryAgain() {
        prefs.setMacSensorChosen(.camera, true)
        let section = SensorsSection()

        XCTAssertEqual(section.status.action, .retry)
        XCTAssertFalse(section.actionButton.isHidden)
    }

    func testAnErrorIsShownInFullOnItsOwnLine() {
        let section = SensorsSection()
        let message = "The Mobile App integration is not enabled in Home Assistant."
        section.show(.init(text: "Not connected", color: .systemRed, action: .retry, error: message))

        XCTAssertFalse(section.errorRow.isHidden)
        XCTAssertEqual(section.errorRow.titleLabel.stringValue, message)

        section.show(.init(text: "Shared", color: .systemGreen))
        XCTAssertTrue(section.errorRow.isHidden)
        XCTAssertTrue(section.actionButton.isHidden)
    }
}

final class MacSensorsSectionTests: SensorsTestCase {

    /// "Off" next to a switch that is off says the same thing twice.
    func testTheStateShowsOnlyWhileTheSensorIsOn() {
        prefs.setMacSensorChosen(.camera, true)
        let section = MacSensorsSection()

        XCTAssertFalse(section.cameraStateLabel.isHidden)
        XCTAssertTrue(section.microphoneStateLabel.isHidden)
        XCTAssertTrue(section.activeStateLabel.isHidden)
    }

    /// A picked sensor's switch stays on, so it must not look usable, nor the
    /// sensor look active.
    func testSensorsAreDimmedWhileSharingIsOff() {
        prefs.setMacSensorChosen(.camera, true)
        prefs.setMacSensorChosen(.active, true)
        prefs.setMacSensorChosen(.microphone, true)
        XCTAssertTrue(MacSensorsSection().cameraSwitch.isEnabled)

        prefs.sensorSharingEnabled = false
        let section = MacSensorsSection()
        XCTAssertEqual(section.cameraSwitch.state, .on)
        XCTAssertFalse(section.cameraSwitch.isEnabled)
        XCTAssertTrue(section.cameraStateLabel.isHidden)
        XCTAssertFalse(section.idlePopUp.isEnabled)
        XCTAssertFalse(section.excludedAppsButton.isEnabled)
    }

    /// Without Pro nothing is watched, so there is no state to show.
    func testNoStateShowsWithoutPro() {
        prefs.setMacSensorChosen(.camera, true)
        ProStatusCache.shared.isPro = false
        let section = MacSensorsSection()

        XCTAssertTrue(section.cameraStateLabel.isHidden)
        XCTAssertFalse(section.cameraSwitch.isEnabled)
    }

    /// In languages with a long description, that wraps instead.
    func testTheStateIsNeverShortened() {
        prefs.setMacSensorChosen(.active, true)
        let section = MacSensorsSection()
        section.activeStateLabel.stringValue = "Wird im Moment nicht verwendet"
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 508, height: 1000))
        section.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(section)
        NSLayoutConstraint.activate([
            section.topAnchor.constraint(equalTo: host.topAnchor),
            section.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            section.widthAnchor.constraint(equalToConstant: 508)
        ])
        host.layoutSubtreeIfNeeded()

        XCTAssertGreaterThanOrEqual(section.activeStateLabel.frame.width, section.activeStateLabel.intrinsicContentSize.width)
    }

    func testOptionsFollowTheirSensor() {
        let off = MacSensorsSection()
        XCTAssertFalse(off.idlePopUp.isEnabled)
        XCTAssertFalse(off.excludedAppsButton.isEnabled)

        prefs.setMacSensorChosen(.active, true)
        prefs.setMacSensorChosen(.microphone, true)
        let on = MacSensorsSection()
        XCTAssertTrue(on.idlePopUp.isEnabled)
        XCTAssertTrue(on.excludedAppsButton.isEnabled)
    }
}

final class MicrophoneExclusionsPanelTests: SensorsTestCase {

    func testAddingAnAppPutsItAtTheEndOnce() {
        let panel = MicrophoneExclusionsPanel()
        panel.add(" My recorder ")
        panel.add("my recorder")
        panel.add("  ")

        XCTAssertEqual(prefs.macSensorExcludedApps, MacSensorExclusionMatcher.defaultExclusions + ["My recorder"])
    }

    func testDefaultsCanBeRestoredOnlyAfterAChange() {
        let panel = MicrophoneExclusionsPanel()
        XCTAssertFalse(panel.restoreDefaultsButton.isEnabled)

        panel.add("My recorder")
        XCTAssertTrue(panel.restoreDefaultsButton.isEnabled)
    }
}

final class FilePairingStoreTests: XCTestCase {

    /// The page shows "paired" as soon as the iPhone is done.
    func testPairingAndUnpairingAreReported() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("pairings-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let changed = expectation(description: "reported")
        changed.expectedFulfillmentCount = 2
        let store = FilePairingStore(fileURL: file) { changed.fulfill() }

        try await store.store(controllerIdentifier: "iPhone", publicKey: Data([1]))
        try await store.remove(controllerIdentifier: "iPhone")
        await fulfillment(of: [changed], timeout: 1)
    }
}
