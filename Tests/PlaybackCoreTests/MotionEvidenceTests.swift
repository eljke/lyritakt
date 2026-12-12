import XCTest
@testable import PlaybackCore

final class MotionEvidenceTests: XCTestCase {
    private func assess(_ speed: Double, _ uncertainty: Double = 0.1,
                        accuracy: Double = 8, age: Double = 1,
                        reduced: Bool = false) -> MotionEvidence {
        MotionEvidence.assess(speed: speed, speedAccuracy: uncertainty,
                              horizontalAccuracy: accuracy, sampleAge: age,
                              reducedAccuracy: reduced)
    }

    func testFreshMotionSignal() {
        XCTAssertEqual(assess(2), .motionDetected)
        XCTAssertEqual(assess(12, 3), .motionDetected)
    }

    func testQuietDoesNotMeanParked() {
        XCTAssertEqual(assess(0), .noMotionDetected)
        XCTAssertEqual(assess(0.3, 0.3), .unknown)
        XCTAssertEqual(assess(1.0, 0.4), .unknown)
    }

    func testInvalidMeasurements() {
        XCTAssertEqual(assess(-1), .unknown)
        XCTAssertEqual(assess(.nan), .unknown)
        XCTAssertEqual(assess(.infinity), .unknown)
        XCTAssertEqual(assess(3, -1), .unknown)
        XCTAssertEqual(assess(3, .infinity), .unknown)
        XCTAssertEqual(assess(3, accuracy: -1), .unknown)
        XCTAssertEqual(assess(3, accuracy: 80), .unknown)
    }

    func testStaleFutureAndReducedAccuracy() {
        XCTAssertEqual(assess(3, age: 11), .unknown)
        XCTAssertEqual(assess(3, age: -2), .unknown)
        XCTAssertEqual(assess(3, age: .nan), .unknown)
        XCTAssertEqual(assess(3, reduced: true), .unknown)
    }
}
