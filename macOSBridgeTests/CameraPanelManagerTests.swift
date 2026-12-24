import AppKit
import XCTest
@testable import macOSBridge

final class CameraPanelManagerTests: XCTestCase {
    @MainActor
    func testOpeningCamerasWithTheCamerasSettingsSectionSelected() throws {
        let settings = try XCTUnwrap(SettingsWindowController.shared.window)
        let previousTitle = settings.title
        defer { settings.title = previousTitle }
        settings.title = "Cameras"

        let camera = NSWindow()
        camera.title = "Cameras"
        let windows = [settings, camera]
        XCTAssertFalse(CameraPanelManager.isCameraPanel(settings))
        XCTAssertTrue(windows.first(where: CameraPanelManager.isCameraPanel) === camera)

        camera.title = "Other"
        XCTAssertFalse(CameraPanelManager.isCameraPanel(camera))
    }
}
