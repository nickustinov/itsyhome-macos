//
//  MainSwitchTests.swift
//  macOSBridgeTests
//
//  With a pane's main switch off, everything below it stays in view, greyed
//  out: nothing else can be clicked or typed in. People without Pro, who can't
//  turn the switch on, see what it offers that way.
//

import XCTest
@testable import macOSBridge

final class MainSwitchTests: SensorsTestCase {

    private let keys = ["webhookServerEnabled", "camerasEnabled", "NetworkAutoSwitchEnabled", "NetworkRules_HomeKit"]
    private var savedValues: [String: Any] = [:]

    override func setUp() {
        super.setUp()
        for key in keys {
            savedValues[key] = UserDefaults.standard.object(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        }
        prefs.sensorSharingEnabled = false
    }

    override func tearDown() {
        for key in keys {
            UserDefaults.standard.set(savedValues[key], forKey: key)
        }
        savedValues = [:]
        super.tearDown()
    }

    // MARK: - Helpers

    /// What can be clicked or typed in, besides links to web pages.
    private func usableControls(in view: NSView) -> [NSControl] {
        guard !view.isHidden else { return [] }
        if let control = view as? NSControl {
            let isUsable = control is NSButton || control is NSSwitch || (control as? NSTextField)?.isEditable == true
            return control.isEnabled && isUsable && !(control is LinkButton) ? [control] : []
        }
        return view.subviews.flatMap(usableControls)
    }

    private func visibleRows(in view: NSView) -> [SettingsRow] {
        guard !view.isHidden else { return [] }
        return (view as? SettingsRow).map { [$0] } ?? view.subviews.flatMap(visibleRows)
    }

    private func assertOnlyTheMainSwitchIsUsable(_ pane: SettingsPane, file: StaticString = #filePath, line: UInt = #line) {
        let usable = usableControls(in: pane)
        XCTAssertEqual(usable.count, 1, "\(usable)", file: file, line: line)
        XCTAssertEqual((usable.first as? NSSwitch)?.state, .off, file: file, line: line)

        let rows = visibleRows(in: pane)
        XCTAssertGreaterThan(rows.count, 1, file: file, line: line)
        XCTAssertFalse(rows[0].isDimmed, file: file, line: line)
        XCTAssertTrue(rows.dropFirst().allSatisfy(\.isDimmed), file: file, line: line)
    }

    /// A sensor and an automation that sets it, removed after the test.
    private func addSensorAndAutomation() throws {
        let device = try VirtualDeviceStore.shared.add(name: "Test \(UUID().uuidString)", type: .contact, role: .door, room: nil)
        let automation = Automation(
            id: UUID(),
            name: "Test",
            enabled: true,
            trigger: .accessoryState(AccessoryStateTrigger(characteristicId: UUID(), accessoryName: "Door", characteristicLabel: "Contact", comparator: .equal, value: 1)),
            conditions: [.duration(seconds: 60)],
            actions: [.setVirtualSensor(SetVirtualSensorAction(deviceId: device.id, rePulse: .init(enabled: false, intervalSeconds: 60)))]
        )
        AutomationStore.shared.upsert(automation)
        addTeardownBlock {
            AutomationStore.shared.remove(id: automation.id)
            VirtualDeviceStore.shared.remove(id: device.id)
        }
    }

    // MARK: - Panes

    func testSensors() throws {
        prefs.setMacSensorChosen(.active, true)
        prefs.setMacSensorChosen(.microphone, true)
        try addSensorAndAutomation()

        assertOnlyTheMainSwitchIsUsable(SensorsSection())
    }

    func testNetworks() {
        prefs.homeKitNetworkRules = [HomeKitNetworkRule(id: UUID(), ssid: "Home", homeId: "1", homeName: "Home")]

        assertOnlyTheMainSwitchIsUsable(NetworksSection())
    }

    func testWebhooks() {
        assertOnlyTheMainSwitchIsUsable(WebhooksSection())
    }

    func testCameras() {
        let section = CamerasSection()
        assertOnlyTheMainSwitchIsUsable(section)

        // The table makes its rows when they are needed
        let camera = CameraData(uniqueIdentifier: UUID(), name: "Garden", hasMotionSensor: true)
        XCTAssertEqual(usableControls(in: section.createCameraRowView(camera: camera, row: 0)), [])

        prefs.camerasEnabled = true
        XCTAssertFalse(usableControls(in: section.createCameraRowView(camera: camera, row: 0)).isEmpty)
    }

    // MARK: - Without Pro

    /// Not even the main switch can be used, but everything is there to see.
    func testNothingIsHiddenWithoutPro() throws {
        try addSensorAndAutomation()
        let panes: [() -> SettingsPane] = [{ SensorsSection() }, { NetworksSection() }, { WebhooksSection() }, { CamerasSection() }]
        for makePane in panes {
            let rowsWithPro = visibleRows(in: makePane()).count
            ProStatusCache.shared.isPro = false
            let pane = makePane()
            ProStatusCache.shared.isPro = true

            XCTAssertEqual(visibleRows(in: pane).count, rowsWithPro)
            XCTAssertTrue(visibleRows(in: pane).dropFirst().allSatisfy(\.isDimmed))
            XCTAssertTrue(usableControls(in: pane).allSatisfy { !($0 is NSSwitch) })
        }
    }

    // MARK: - Flipping the switch

    func testFlippingTheSwitchUpdatesTheSensors() throws {
        try addSensorAndAutomation()
        let section = SensorsSection()

        prefs.sensorSharingEnabled = true
        section.parts.forEach { $0.isActive = SensorsSection.isActive }
        for part in section.parts {
            XCTAssertFalse(usableControls(in: part).isEmpty)
            XCTAssertTrue(visibleRows(in: part).allSatisfy { !$0.isDimmed })
        }

        prefs.sensorSharingEnabled = false
        section.parts.forEach { $0.isActive = SensorsSection.isActive }
        for part in section.parts {
            XCTAssertEqual(usableControls(in: part), [])
            XCTAssertTrue(visibleRows(in: part).allSatisfy(\.isDimmed))
        }
    }

    /// Virtual sensors and rules open by a click on their text.
    func testClickingARowEditsItWhileTheSwitchIsOn() throws {
        prefs.sensorSharingEnabled = true
        try addSensorAndAutomation()
        for part in [VirtualSensorsSection(), AutomationsSection()] as [SettingsPane & SensorsPart] {
            let row = try XCTUnwrap(visibleRows(in: part).first { $0.titleLabel.stringValue.hasPrefix("Test") })
            row.onClick?()
            XCTAssertTrue(row.isHiddenOrHasHiddenAncestor, "\(type(of: part))")

            part.isActive = false
            XCTAssertTrue(visibleRows(in: part).allSatisfy { $0.onClick == nil }, "\(type(of: part))")
        }
    }

    /// A form that was open when the switch went off is closed.
    func testAnOpenFormCloses() {
        prefs.sensorSharingEnabled = true
        let section = VirtualSensorsSection()
        section.addSensorButton.performClick(nil)
        XCTAssertTrue(section.addSensorButton.isHiddenOrHasHiddenAncestor)

        section.isActive = false
        XCTAssertFalse(section.addSensorButton.isHiddenOrHasHiddenAncestor)
    }
}
