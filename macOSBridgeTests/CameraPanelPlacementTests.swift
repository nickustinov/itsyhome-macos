//
//  CameraPanelPlacementTests.swift
//  macOSBridgeTests
//

import XCTest
@testable import macOSBridge

final class CameraPanelPlacementTests: XCTestCase {

    // Visible frames in screen coordinates (origin bottom left): a laptop
    // screen and a larger one to its right, set a little lower.
    private let laptop = CGRect(x: 0, y: 0, width: 1512, height: 944)
    private let external = CGRect(x: 1512, y: -200, width: 2560, height: 1415)

    // MARK: - Popped-out grid

    func testKeepsTheGridWhereItWasLeft() {
        let saved = CGRect(x: 2000, y: 300, width: 900, height: 600)
        let frame = CameraPanelPlacement.poppedOutGridFrame(saved: saved, screens: [laptop, external], fallback: laptop)
        XCTAssertEqual(frame, saved)
    }

    func testMovesTheGridToTheTopRightWhenItsScreenIsGone() {
        let saved = CGRect(x: 2000, y: 300, width: 900, height: 600)
        let frame = CameraPanelPlacement.poppedOutGridFrame(saved: saved, screens: [laptop], fallback: laptop)
        XCTAssertEqual(frame, CGRect(x: 1512 - 900 - 16, y: 944 - 600 - 16, width: 900, height: 600))
    }

    func testPullsAGridHangingOffItsScreenBackOnIt() {
        let saved = CGRect(x: 1200, y: 700, width: 600, height: 400)
        let frame = CameraPanelPlacement.poppedOutGridFrame(saved: saved, screens: [laptop], fallback: laptop)
        XCTAssertEqual(frame, CGRect(x: 912, y: 544, width: 600, height: 400))
    }

    func testAGridAcrossTwoScreensGoesToTheOneShowingMostOfIt() {
        let saved = CGRect(x: 1300, y: 300, width: 600, height: 400)
        let frame = CameraPanelPlacement.poppedOutGridFrame(saved: saved, screens: [laptop, external], fallback: laptop)
        XCTAssertEqual(frame, CGRect(x: 1512, y: 300, width: 600, height: 400))
    }

    func testKeepsTheGridWithinThePanelSizeBounds() {
        let small = CameraPanelPlacement.poppedOutGridFrame(saved: CGRect(x: 100, y: 100, width: 200, height: 100), screens: [laptop], fallback: laptop)
        XCTAssertEqual(small, CGRect(x: 100, y: 100, width: CameraPanelBounds.minWidth, height: CameraPanelBounds.minHeight))

        let large = CameraPanelPlacement.poppedOutGridFrame(saved: CGRect(x: 1600, y: -200, width: 3000, height: 2000), screens: [laptop, external], fallback: laptop)
        XCTAssertEqual(large.size, CGSize(width: CameraPanelBounds.maxWidth, height: CameraPanelBounds.maxHeight))
        XCTAssertTrue(external.contains(large))
    }

    func testNeverLargerThanTheScreen() {
        let frame = CameraPanelPlacement.poppedOutGridFrame(saved: CGRect(x: 0, y: 0, width: 1600, height: 1400), screens: [laptop], fallback: laptop)
        XCTAssertEqual(frame, laptop)
    }

    // MARK: - A camera opened from the popped-out grid

    func testCameraOpensAtTheGridsTopLeftCorner() {
        let grid = CGRect(x: 2000, y: 300, width: 900, height: 600)
        let frame = CameraPanelPlacement.streamFrame(size: CGSize(width: 530, height: 298), anchoredTo: grid, screens: [laptop, external])
        XCTAssertEqual(frame, CGRect(x: 2000, y: 602, width: 530, height: 298))
    }

    func testCameraWiderThanTheGridStaysOnTheGridsScreen() {
        let grid = CGRect(x: 3700, y: 300, width: 360, height: 600)
        let frame = CameraPanelPlacement.streamFrame(size: CGSize(width: 530, height: 298), anchoredTo: grid, screens: [laptop, external])
        XCTAssertEqual(frame, CGRect(x: 4072 - 530, y: 602, width: 530, height: 298))
    }

    func testMovingTheCameraTakesTheGridsCornerAlong() {
        let camera = CGRect(x: 2100, y: 650, width: 530, height: 298)
        let grid = CameraPanelPlacement.gridFrame(following: camera, gridSize: CGSize(width: 900, height: 600))
        XCTAssertEqual(grid, CGRect(x: 2100, y: 348, width: 900, height: 600))
    }

    // MARK: - Arrow keys

    func testTheNextCameraKeepsTheOpenOnesCornerAndWidth() {
        let open = CGRect(x: 100, y: 400, width: 800, height: 450)
        let frame = CameraPanelPlacement.steppedStreamFrame(from: open, aspectRatio: 2, widths: 400...1200, screens: [laptop])
        XCTAssertEqual(frame, CGRect(x: 100, y: 450, width: 800, height: 400))
    }

    func testAPortraitCameraFitsTheScreen() {
        let open = CGRect(x: 100, y: 400, width: 800, height: 450)
        let frame = CameraPanelPlacement.steppedStreamFrame(from: open, aspectRatio: 0.5, widths: 400...1200, screens: [laptop])
        XCTAssertEqual(frame, CGRect(x: 100, y: 0, width: 472, height: 944))
    }
}
