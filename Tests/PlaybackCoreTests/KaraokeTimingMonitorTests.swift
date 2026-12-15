import XCTest
@testable import PlaybackCore

final class KaraokeTimingMonitorTests: XCTestCase {
    private let start = ContinuousClock().now
    private func lines() throws -> [TimedLine] {
        try LRC.parse("[00:01.00]A\n[00:02.00]B\n[00:03.00]C\n[00:04.00]D")
    }

    private func anchor(_ position: Int = 0, paused: Bool = false, speed: Double = 1) -> PlaybackAnchor {
        .init(positionMS: position, durationMS: 10000, isPaused: paused, speed: speed, observedAt: start)
    }

    func testNaturalTransitionsMeasureLocalSampleLag() throws {
        let lyrics = try lines()
        let source = anchor()
        var monitor = KaraokeTimingMonitor()
        for ms in [900, 1040, 1990, 2090, 2990, 3020] {
            monitor.record(frame: .make(lines: lyrics, anchor: source, offsetMS: 0,
                                        at: start.advanced(by: .milliseconds(ms))), anchor: source, offsetMS: 0)
        }
        XCTAssertEqual(monitor.statistics.samples, 3)
        XCTAssertEqual(monitor.statistics.medianMS, 40)
        XCTAssertEqual(monitor.statistics.p95MS, 90)
        XCTAssertEqual(monitor.statistics.maximumMS, 90)
    }

    func testSeekPauseAndAnchorRefreshDoNotPolluteLag() throws {
        let lyrics = try lines()
        var monitor = KaraokeTimingMonitor()
        let first = anchor()
        monitor.record(frame: .make(lines: lyrics, anchor: first, offsetMS: 0, at: start), anchor: first, offsetMS: 0)
        let seek = anchor(3500, paused: true)
        monitor.record(frame: .make(lines: lyrics, anchor: seek, offsetMS: 0, at: start), anchor: seek, offsetMS: 0)
        let resume = anchor(3500)
        monitor.record(frame: .make(lines: lyrics, anchor: resume, offsetMS: 0, at: start), anchor: resume, offsetMS: 0)
        XCTAssertEqual(monitor.statistics.samples, 0)
        XCTAssertEqual(monitor.statistics.reanchors, 2)
        monitor.record(frame: .make(lines: lyrics, anchor: resume, offsetMS: 0,
                                    at: start.advanced(by: .milliseconds(550))), anchor: resume, offsetMS: 0)
        XCTAssertEqual(monitor.statistics.maximumMS, 50)
    }

    func testSkippedCuesAndInterruptedSequence() throws {
        let lyrics = try lines()
        let source = anchor()
        var monitor = KaraokeTimingMonitor()
        for ms in [900, 3100] {
            monitor.record(frame: .make(lines: lyrics, anchor: source, offsetMS: 0,
                                        at: start.advanced(by: .milliseconds(ms))), anchor: source, offsetMS: 0)
        }
        XCTAssertEqual(monitor.statistics.skippedCues, 2)
        XCTAssertEqual(monitor.statistics.samples, 0)
        monitor.breakSequence()
        monitor.record(frame: .make(lines: lyrics, anchor: source, offsetMS: 0,
                                    at: start.advanced(by: .milliseconds(4100))), anchor: source, offsetMS: 0)
        XCTAssertEqual(monitor.statistics.samples, 0)
    }

    func testSpeedAndOffset() throws {
        let lyrics = try lines()
        let source = anchor(speed: 2)
        var monitor = KaraokeTimingMonitor()
        for ms in [350, 425] {
            monitor.record(frame: .make(lines: lyrics, anchor: source, offsetMS: 200,
                                        at: start.advanced(by: .milliseconds(ms))), anchor: source, offsetMS: 200)
        }
        XCTAssertEqual(monitor.statistics.maximumMS, 25)
    }
}
