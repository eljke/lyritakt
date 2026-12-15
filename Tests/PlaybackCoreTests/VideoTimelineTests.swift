import XCTest
@testable import PlaybackCore

final class VideoTimelineTests: XCTestCase {
    private let start = ContinuousClock().now

    func testShiftedCuesAndLeadIn() throws {
        let lines = try LRC.parse("[00:01]A\n[00:03]B\n[00:06]C")
        let movie = try XCTUnwrap(VideoTimeline(lines: lines, durationMS: 5500, offsetMS: 500))
        XCTAssertEqual(movie.times, [0, 500, 2500])
        XCTAssertNil(movie.window(at: 499)?.current)
        XCTAssertEqual(movie.window(at: 500)?.current, "A")
        XCTAssertEqual(movie.window(at: 4500)?.previous, "A")
        XCTAssertEqual(movie.window(at: 4500)?.current, "B")
        XCTAssertNil(movie.window(at: 5500))
    }

    func testPauseSeekAndExpiry() throws {
        let lines = try LRC.parse("[00:00]A\n[00:02]B")
        let movie = try XCTUnwrap(VideoTimeline(lines: lines, durationMS: 5000, offsetMS: 0))
        func target(_ ms: Int, paused: Bool = false, age: Int = 0, duration: Int = 5000) -> VideoTimeline.Target? {
            let anchor = PlaybackAnchor(positionMS: ms, durationMS: duration, isPaused: paused, speed: 1, observedAt: start)
            return movie.target(anchor: anchor, at: start.advanced(by: .milliseconds(age)), freshness: .seconds(45))
        }
        XCTAssertEqual(target(200, paused: true, age: 3100)?.positionMS, 200)
        XCTAssertEqual(target(200, paused: true)?.rate, 0)
        XCTAssertEqual(target(200, age: 3100)?.positionMS, 3300)
        XCTAssertEqual(target(3100)?.window.current, "B")
        XCTAssertEqual(target(100)?.window.current, "A")
        XCTAssertNil(target(5000))
        XCTAssertNil(target(20, paused: true, age: 45000))
        XCTAssertNil(target(20, duration: 6000))
        XCTAssertNil(movie.target(anchor: nil, at: start, freshness: .seconds(45)))
    }

    func testNaturalEndCanWaitForNextTrackOnlyWhileFresh() throws {
        let old = try XCTUnwrap(VideoTimeline(lines: LRC.parse("[00:00]Old"), durationMS: 5000, offsetMS: 0))
        let anchor = PlaybackAnchor(positionMS: 4900, durationMS: 5000, isPaused: false, speed: 1, observedAt: start)
        let end = start.advanced(by: .milliseconds(100))
        XCTAssertFalse(old.waitingForNextTrack(anchor: anchor, at: start))
        XCTAssertNil(old.target(anchor: anchor, at: end, freshness: .seconds(45)))
        XCTAssertTrue(old.waitingForNextTrack(anchor: anchor, at: end))
        XCTAssertFalse(old.waitingForNextTrack(anchor: anchor, at: start.advanced(by: .seconds(45))))
        XCTAssertFalse(old.waitingForNextTrack(anchor: nil, at: end))
        let next = try XCTUnwrap(VideoTimeline(lines: LRC.parse("[00:00]New"), durationMS: 5000, offsetMS: 0))
        let fresh = PlaybackAnchor(positionMS: 0, durationMS: 5000, isPaused: false, speed: 1, observedAt: end)
        XCTAssertEqual(next.target(anchor: fresh, at: end, freshness: .seconds(45))?.window.current, "New")
    }

    func testFinalHoldSplitsTheRemainingTimeEvenly() throws {
        let lines = try LRC.parse("[00:00]A\n[00:04]B")
        let movie = try XCTUnwrap(VideoTimeline(lines: lines, durationMS: 8000, offsetMS: 0))
        XCTAssertEqual(movie.sampleTimes, [0, 4000, 6000])
        XCTAssertEqual(movie.window(at: 6000)?.current, "B")
        let short = try XCTUnwrap(VideoTimeline(lines: lines, durationMS: 4001, offsetMS: 0))
        XCTAssertEqual(short.sampleTimes, [0, 4000])
    }

    func testNoEmptyOrUnboundedMovie() throws {
        XCTAssertNil(VideoTimeline(lines: [], durationMS: 1200, offsetMS: 0))
        let lines = try LRC.parse("[00:02]A")
        XCTAssertNil(VideoTimeline(lines: lines, durationMS: 1000, offsetMS: 0))
        XCTAssertNil(VideoTimeline(lines: lines, durationMS: 3_600_000, offsetMS: 0))
    }
}
