import Foundation
import XCTest
@testable import PlaybackCore

final class SyncRecoveryTests: XCTestCase {
    func testBackoffCapAndReset() {
        var policy = ReconnectBackoff()
        for seconds in [2, 4, 8, 16, 32, 60, 60] {
            XCTAssertEqual(policy.nextDelay(jitter: 0), .seconds(seconds))
        }
        policy.reset()
        XCTAssertEqual(policy.nextDelay(jitter: 0.5), .milliseconds(2500))
        policy.reset()
        XCTAssertEqual(policy.nextDelay(jitter: .nan), .seconds(2))
    }

    func testServerWindowSurvivesEarlierRetryAndExpiry() {
        let now = Date(timeIntervalSince1970: 1000)
        let deadline = YnisonRetryWindow.deadline(now: now, current: nil, delay: 7200)
        XCTAssertEqual(YnisonRetryWindow.remaining(until: deadline, now: now.addingTimeInterval(30)), 7170)
        XCTAssertEqual(YnisonRetryWindow.deadline(now: now.addingTimeInterval(30), current: deadline, delay: 5), deadline)
        XCTAssertEqual(YnisonRetryWindow.remaining(until: deadline, now: deadline), 0)
        XCTAssertEqual(YnisonRetryWindow.serverDelay(goAway: 7200, ladder: [1000], isLimited: false, code: 500140000), 60)
        XCTAssertEqual(YnisonRetryWindow.serverDelay(goAway: 45, ladder: [1000], isLimited: false, code: 500140000), 45)
        XCTAssertEqual(YnisonRetryWindow.serverDelay(goAway: 0, ladder: [1000, 5000, 30000], isLimited: false, code: 500140000), 300)
        XCTAssertEqual(YnisonRetryWindow.serverDelay(goAway: 0, ladder: [], isLimited: false, code: 500140000), 300)
    }

    func testFailureCounters() {
        var metrics = SyncRecoveryMetrics()
        metrics.recordAttempt()
        metrics.recordFrame()
        for failure in [YnisonFailure.idle, .unavailable, .throttled(30), .unauthorized] {
            metrics.recordFailure(failure)
        }
        XCTAssertEqual(metrics.connectionAttempts, 1)
        XCTAssertEqual(metrics.receivedFrames, 1)
        XCTAssertEqual(metrics.idleTimeouts, 1)
        XCTAssertEqual(metrics.transientFailures, 1)
        XCTAssertEqual(metrics.throttles, 1)
        XCTAssertEqual(metrics.terminalFailures, 1)
    }

    func testPredictionResidualNotSmoothed() {
        let now = ContinuousClock().now
        let first = PlaybackAnchor(positionMS: 2000, durationMS: 20000, isPaused: false, speed: 1, observedAt: now)
        var metrics = SyncRecoveryMetrics()
        for position in [3050, 1000] {
            let next = PlaybackAnchor(positionMS: position, durationMS: 20000, isPaused: false, speed: 1,
                                      observedAt: now.advanced(by: .seconds(1)))
            metrics.recordCorrection(previous: first, received: next)
        }
        XCTAssertEqual(metrics.anchorComparisons, 2)
        XCTAssertEqual(metrics.lastCorrectionMS, -2000)
        XCTAssertEqual(metrics.maximumAbsoluteCorrectionMS, 2000)
        XCTAssertEqual(metrics.largeCorrections, 1)
    }

    func testRejectsStaleAndOutOfOrderAnchors() {
        let now = ContinuousClock().now
        let first = PlaybackAnchor(positionMS: 0, durationMS: 60000, isPaused: false, speed: 1, observedAt: now)
        var metrics = SyncRecoveryMetrics()
        metrics.recordCorrection(previous: first, received: first)
        for time in [now.advanced(by: .seconds(-1)), now.advanced(by: .seconds(45))] {
            let next = PlaybackAnchor(positionMS: 10, durationMS: 60000, isPaused: false, speed: 1, observedAt: time)
            metrics.recordCorrection(previous: first, received: next)
        }
        XCTAssertEqual(metrics.anchorComparisons, 0)
        XCTAssertNil(metrics.lastCorrectionMS)
    }
}
