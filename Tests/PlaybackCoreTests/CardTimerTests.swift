import XCTest
@testable import PlaybackCore

final class CardTimerTests: XCTestCase {
    let now = ContinuousClock().now
    let date = Date(timeIntervalSince1970: 1000)

    func testPlayingTimerKeepsOriginalDeadline() throws {
        let anchor = PlaybackAnchor(positionMS: 3000, durationMS: 24000, isPaused: false, speed: 1, observedAt: now)
        let timer = try XCTUnwrap(CardTimer(anchor: anchor, at: now.advanced(by: .seconds(2)), date: date))
        XCTAssertEqual(timer.start, date.addingTimeInterval(-5))
        XCTAssertEqual(timer.end, date.addingTimeInterval(19))
        XCTAssertNil(CardTimer(anchor: anchor, at: now.advanced(by: .seconds(21)), date: date))
    }

    func testPauseAndSeek() throws {
        let paused = PlaybackAnchor(positionMS: 14000, durationMS: 24000, isPaused: true, speed: 1, observedAt: now)
        XCTAssertNil(CardTimer(anchor: paused, at: now, date: date))
        let seek = PlaybackAnchor(positionMS: 18000, durationMS: 24000, isPaused: false, speed: 1, observedAt: now)
        XCTAssertEqual(CardTimer(anchor: seek, at: now, date: date)?.end, date.addingTimeInterval(6))
    }
}
