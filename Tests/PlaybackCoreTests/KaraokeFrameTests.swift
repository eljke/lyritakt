import XCTest
@testable import PlaybackCore

final class KaraokeFrameTests: XCTestCase {
    private let start = ContinuousClock().now

    private func lines() throws -> [TimedLine] {
        try LRC.parse("[00:02.00]Alpha\n[00:04.00]Beta\n[00:06.00]\n[00:08.00]Gamma")
    }

    private func anchor(_ position: Int = 0, paused: Bool = false, speed: Double = 1) -> PlaybackAnchor {
        .init(positionMS: position, durationMS: 10000, isPaused: paused, speed: speed, observedAt: start)
    }

    func testBoundariesAndInstrumental() throws {
        let lyrics = try lines()
        func frame(_ ms: Int) -> KaraokeFrame {
            .make(lines: lyrics, anchor: anchor(), offsetMS: 0, at: start.advanced(by: .milliseconds(ms)))
        }
        XCTAssertEqual(frame(1999).phase, .beforeFirstLine)
        XCTAssertEqual(frame(1999).next, "Alpha")
        XCTAssertEqual(frame(2000).current, "Alpha")
        XCTAssertEqual(frame(3000).cueProgress, 0.5, accuracy: 0.001)
        XCTAssertEqual(frame(4000).previous, "Alpha")
        XCTAssertEqual(frame(4000).current, "Beta")
        XCTAssertEqual(frame(6000).phase, .instrumental)
        XCTAssertEqual(frame(8000).next, nil)
        XCTAssertEqual(frame(10000).phase, .finished)
        XCTAssertNil(frame(10000).current)
    }

    func testPauseSeekAndSpeed() throws {
        let lyrics = try lines()
        let later = start.advanced(by: .seconds(3))
        let paused = KaraokeFrame.make(lines: lyrics, anchor: anchor(3000, paused: true), offsetMS: 0, at: later)
        XCTAssertTrue(paused.paused)
        XCTAssertEqual(paused.positionMS, 3000)
        XCTAssertEqual(paused.current, "Alpha")
        let sought = KaraokeFrame.make(lines: lyrics, anchor: anchor(8000, paused: true), offsetMS: 0, at: later)
        XCTAssertEqual(sought.current, "Gamma")
        let back = KaraokeFrame.make(lines: lyrics, anchor: anchor(2000, paused: true), offsetMS: 0, at: later)
        XCTAssertEqual(back.current, "Alpha")
        let faster = KaraokeFrame.make(lines: lyrics, anchor: anchor(speed: 2), offsetMS: 0, at: later)
        XCTAssertEqual(faster.phase, .instrumental)
    }

    func testOffsetAndClampedEnd() throws {
        let lyrics = try lines()
        let instant = start.advanced(by: .milliseconds(3500))
        XCTAssertEqual(KaraokeFrame.make(lines: lyrics, anchor: anchor(), offsetMS: 500, at: instant).current, "Beta")
        XCTAssertEqual(KaraokeFrame.make(lines: lyrics, anchor: anchor(), offsetMS: -500, at: instant).current, "Alpha")
        let ended = KaraokeFrame.make(lines: lyrics, anchor: anchor(10000), offsetMS: -5000, at: start)
        XCTAssertEqual(ended.phase, .finished)
    }

    func testMissingAndStaleSourcesHideLyrics() throws {
        let lyrics = try lines()
        XCTAssertEqual(KaraokeFrame.make(lines: [], anchor: anchor(), offsetMS: 0, at: start).phase, .noLyrics)
        XCTAssertEqual(KaraokeFrame.make(lines: lyrics, anchor: nil, offsetMS: 0, at: start).phase, .disconnected)
        let stale = KaraokeFrame.make(lines: lyrics, anchor: anchor(3000, paused: true), offsetMS: 0,
                                      at: start.advanced(by: .seconds(45)))
        XCTAssertEqual(stale.phase, .disconnected)
        XCTAssertNil(stale.current)
        XCTAssertEqual(KaraokeFrame.make(lines: lyrics, anchor: anchor(speed: .nan), offsetMS: 0, at: start).phase, .disconnected)
    }

    func testReplacementUsesOnlyNewLines() throws {
        let replacement = try LRC.parse("[00:00.00]New source")
        let frame = KaraokeFrame.make(lines: replacement, anchor: anchor(4000), offsetMS: 0, at: start)
        XCTAssertEqual(frame.current, "New source")
        XCTAssertNil(frame.previous)
        XCTAssertNil(frame.next)
    }
}
