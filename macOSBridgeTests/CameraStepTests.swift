//
//  CameraStepTests.swift
//  macOSBridgeTests
//

import XCTest
@testable import macOSBridge

final class CameraStepTests: XCTestCase {

    private let cameras = [UUID(), UUID(), UUID()]

    func testArrowKeys() {
        XCTAssertEqual(CameraStep(keyCode: 123), .previous)
        XCTAssertEqual(CameraStep(keyCode: 124), .next)
        XCTAssertNil(CameraStep(keyCode: 53))
    }

    func testGoesThroughTheCamerasInGridOrder() {
        XCTAssertEqual(CameraStep.next.target(from: cameras[0], in: cameras), cameras[1])
        XCTAssertEqual(CameraStep.previous.target(from: cameras[2], in: cameras), cameras[1])
    }

    func testGoesAroundTheEnds() {
        XCTAssertEqual(CameraStep.next.target(from: cameras[2], in: cameras), cameras[0])
        XCTAssertEqual(CameraStep.previous.target(from: cameras[0], in: cameras), cameras[2])
    }

    func testStaysOnTheOnlyCamera() {
        XCTAssertNil(CameraStep.next.target(from: cameras[0], in: [cameras[0]]))
        XCTAssertNil(CameraStep.previous.target(from: cameras[0], in: [cameras[0]]))
    }

    func testACameraOutsideTheGridLeadsIntoIt() {
        XCTAssertEqual(CameraStep.next.target(from: UUID(), in: cameras), cameras[0])
        XCTAssertEqual(CameraStep.previous.target(from: UUID(), in: cameras), cameras[2])
        XCTAssertNil(CameraStep.next.target(from: UUID(), in: []))
    }
}
