import XCTest
@testable import macOSBridge

final class HACameraSignalingTests: XCTestCase {
    func testCancellingBeforeAuthenticationDoesNotStartTheSocket() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await HACameraSignaling().authenticate {
                XCTFail("A cancelled camera should not start connecting")
            }
        }
        let result = await task.result
        guard case .failure(is CancellationError) = result else {
            return XCTFail("Expected cancellation, got \(result)")
        }
    }

    func testLeavingWhileAuthenticatingDoesNotWaitForTheTimeout() async {
        let signaling = HACameraSignaling()
        let started = expectation(description: "Waiting for authentication")
        let finished = expectation(description: "Cancelled during authentication")
        let task = Task {
            defer { finished.fulfill() }
            try await signaling.authenticate { started.fulfill() }
        }
        await fulfillment(of: [started], timeout: 2)
        task.cancel()
        await fulfillment(of: [finished], timeout: 2)
        // A late disconnect must not resume the same continuation again.
        signaling.disconnect()
        let result = await task.result
        guard case .failure(is CancellationError) = result else {
            return XCTFail("Expected cancellation, got \(result)")
        }
    }
}
