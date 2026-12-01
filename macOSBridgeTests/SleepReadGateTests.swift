//
//  SleepReadGateTests.swift
//  macOSBridgeTests
//

import XCTest
@testable import macOSBridge

final class SleepReadGateTests: XCTestCase {

    private let lamp = UUID()
    private let lock = UUID()

    func testReadsWhileAwake() {
        var gate = SleepReadGate()

        XCTAssertTrue(gate.allowsRead(of: lamp))
    }

    func testHoldsReadsWhileAsleep() {
        var gate = SleepReadGate()
        gate.systemWillSleep()

        XCTAssertFalse(gate.allowsRead(of: lamp))
        XCTAssertFalse(gate.allowsRead(of: lamp), "Every dark wake is held, not just the first")
    }

    func testWakeReturnsEachHeldAccessoryOnce() {
        var gate = SleepReadGate()
        gate.systemWillSleep()
        for _ in 0..<3 {
            _ = gate.allowsRead(of: lamp)
            _ = gate.allowsRead(of: lock)
        }

        XCTAssertEqual(gate.systemDidWake(), [lamp, lock])
        XCTAssertTrue(gate.systemDidWake().isEmpty, "Display wake and unlock follow the system wake")
    }

    func testReadsAgainAfterWake() {
        var gate = SleepReadGate()
        gate.systemWillSleep()
        _ = gate.systemDidWake()

        XCTAssertTrue(gate.allowsRead(of: lamp))
        XCTAssertTrue(gate.systemDidWake().isEmpty, "A read that went ahead is not held")
    }

    func testRepeatedSleepKeepsHeldAccessories() {
        var gate = SleepReadGate()
        gate.systemWillSleep()
        _ = gate.allowsRead(of: lamp)
        gate.systemWillSleep()

        XCTAssertEqual(gate.systemDidWake(), [lamp])
    }
}
