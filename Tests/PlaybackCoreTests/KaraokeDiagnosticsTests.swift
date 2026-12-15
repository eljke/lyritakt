import XCTest
@testable import PlaybackCore

final class KaraokeDiagnosticsTests: XCTestCase {
    func testCadenceNearCueAndAtRest() throws {
        let now = ContinuousClock().now
        let lines = try LRC.parse("[00:00.00]A\n[00:04.00]B")
        func delay(_ position: Int, paused: Bool = false) -> Duration {
            let anchor = PlaybackAnchor(positionMS: position, durationMS: 10000, isPaused: paused, speed: 1, observedAt: now)
            let frame = KaraokeFrame.make(lines: lines, anchor: anchor, offsetMS: 0, at: now)
            return KaraokeSamplingPolicy.delay(frame: frame, lines: lines, speed: anchor.speed)
        }
        XCTAssertEqual(delay(1000), .milliseconds(150))
        XCTAssertEqual(delay(3800), .milliseconds(50))
        XCTAssertEqual(delay(3800, paused: true), .milliseconds(250))
        XCTAssertEqual(delay(10000), .milliseconds(250))
    }

    func testManualSessionIsDistinctFromDemo() throws {
        let source = try JSONDecoder().decode(KaraokeDiagnosticReport.Source.self, from: Data(#""manual""#.utf8))
        XCTAssertNotEqual(source, .demo)
        XCTAssertNotEqual(source, .ynison)
    }

    func testReportRoundTripAndAllowlist() throws {
        let report = KaraokeDiagnosticReport(source: .ynison, appVersion: "0.8.0", operatingSystem: "26.2",
                                             cueSampling: KaraokeTimingMonitor().statistics,
                                             lastControlResponseMS: nil, recovery: SyncRecoveryMetrics())
        let data = try report.encoded()
        XCTAssertEqual(try JSONDecoder().decode(KaraokeDiagnosticReport.self, from: data), report)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), Set(["schemaVersion", "source", "appVersion", "operatingSystem", "cueSampling", "recovery"]))
        XCTAssertEqual(object["source"] as? String, "ynison")
        let nested = try XCTUnwrap(object["recovery"] as? [String: Any])
        XCTAssertEqual(Set(nested.keys), Set(["connectionAttempts", "receivedFrames", "idleTimeouts", "transientFailures",
                                              "throttles", "terminalFailures", "anchorComparisons", "largeCorrections"]))
    }

    func testReportDoesNotInventEmptyLatency() throws {
        let report = KaraokeDiagnosticReport(source: .demo, appVersion: "0.8.0", operatingSystem: "27.2",
                                             cueSampling: KaraokeTimingMonitor().statistics,
                                             lastControlResponseMS: 42, recovery: .init())
        XCTAssertNil(report.cueSampling.p95MS)
        XCTAssertEqual(report.cueSampling.samples, 0)
        XCTAssertEqual(report.lastControlResponseMS, 42)
    }
}
