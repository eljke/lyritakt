import XCTest
@testable import PlaybackCore

final class BackgroundObservationLeaseTests: XCTestCase {
    func testFreshSampleExpiresWithoutMoreEvents() {
        let start = ContinuousClock().now
        var lease = BackgroundObservationLease()
        XCTAssertFalse(lease.allowsObservation(at: start))
        lease.record(.noMotionDetected, sampleAge: 2, at: start)
        XCTAssertTrue(lease.allowsObservation(at: start.advanced(by: .milliseconds(7999))))
        XCTAssertFalse(lease.allowsObservation(at: start.advanced(by: .seconds(8))))
    }

    func testInvalidOrMotionRevokesPreviousSample() {
        let now = ContinuousClock().now
        var lease = BackgroundObservationLease()
        for evidence in [MotionEvidence.unknown, .motionDetected] {
            lease.record(.noMotionDetected, sampleAge: 0, at: now)
            lease.record(evidence, sampleAge: 0, at: now)
            XCTAssertFalse(lease.allowsObservation(at: now))
        }
        lease.record(.noMotionDetected, sampleAge: 0, at: now)
        lease.revoke()
        XCTAssertFalse(lease.allowsObservation(at: now))
    }

    func testOldOrFutureSampleCannotExtendLease() {
        let now = ContinuousClock().now
        var lease = BackgroundObservationLease()
        for age in [10.0, 15, -2, .nan, .infinity] {
            lease.record(.noMotionDetected, sampleAge: age, at: now)
            XCTAssertFalse(lease.allowsObservation(at: now))
        }
        lease.record(.noMotionDetected, sampleAge: -0.5, at: now)
        XCTAssertEqual(lease.remaining(at: now), .seconds(10))
    }
}
