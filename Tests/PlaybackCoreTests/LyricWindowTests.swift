import XCTest
@testable import PlaybackCore

final class LyricWindowTests: XCTestCase {
    private func lyrics() throws -> [TimedLine] {
        try LRC.parse("[00:02.00]Alpha\n[00:04.00]Beta\n[00:06.00]\n[00:08.00]Gamma")
    }

    func testBoundariesAndBlankLine() throws {
        let lines = try lyrics()
        XCTAssertNil(LRC.window(in: [], at: 0))
        let before = LRC.window(in: lines, at: 1999)
        XCTAssertNil(before?.current)
        XCTAssertEqual(before?.next, "Alpha")
        XCTAssertEqual(LRC.window(in: lines, at: 2000)?.current, "Alpha")
        let second = LRC.window(in: lines, at: 4000)
        XCTAssertEqual(second?.previous, "Alpha")
        XCTAssertEqual(second?.current, "Beta")
        XCTAssertEqual(second?.next, "")
        XCTAssertEqual(LRC.window(in: lines, at: 6000)?.current, "")
        XCTAssertNil(LRC.window(in: lines, at: 8000)?.next)
    }

    func testFindsBothChorusesAndSkipsBreaksAndEnd() throws {
        let lines = try LRC.parse("""
        [00:01][00:14]Всё, как раньше
        [00:03]
        [00:05]Куплет
        [00:20]Конец
        """)
        let matches = LRC.searchableLines(in: lines, query: " ВСЕ  как ", durationMS: 20000)
        XCTAssertEqual(matches.map(\.startMS), [1000, 14000])
        XCTAssertEqual(LRC.searchableLines(in: lines, query: "", durationMS: 20000).map(\.startMS), [1000, 5000, 14000])
        XCTAssertTrue(LRC.searchableLines(in: lines, query: "лишнее", durationMS: 20000).isEmpty)
    }

    func testPauseAndResume() throws {
        let lines = try lyrics()
        let start = ContinuousClock().now
        let paused = PlaybackAnchor(positionMS: 3000, durationMS: 12000, isPaused: true, speed: 1, observedAt: start)
        XCTAssertEqual(LRC.window(in: lines, at: paused.position(at: start.advanced(by: .seconds(5))))?.current, "Alpha")
        let resumed = PlaybackAnchor(positionMS: 3000, durationMS: 12000, isPaused: false, speed: 1, observedAt: start)
        XCTAssertEqual(LRC.window(in: lines, at: resumed.position(at: start.advanced(by: .seconds(1))))?.current, "Beta")
    }

    func testSeekBothWaysAndOffset() throws {
        let lines = try lyrics()
        XCTAssertEqual(LRC.window(in: lines, at: 8500)?.current, "Gamma")
        XCTAssertEqual(LRC.window(in: lines, at: 2500)?.current, "Alpha")
        XCTAssertEqual(LRC.window(in: lines, at: 3500 + 500)?.current, "Beta")
        XCTAssertNil(LRC.window(in: lines, at: 2000 - 500)?.current)
    }

    func testTrackReplacementAndMissingLyrics() throws {
        let old = try lyrics()
        let new = try LRC.parse("[00:00.00]New track\n[00:05.00]New next")
        XCTAssertEqual(LRC.window(in: old, at: 2500)?.current, "Alpha")
        XCTAssertEqual(LRC.window(in: new, at: 0)?.current, "New track")
        XCTAssertNil(LRC.window(in: [], at: 0))
    }

    func testFreshnessOfExistingAnchor() {
        let start = ContinuousClock().now
        let anchor = PlaybackAnchor(positionMS: 0, durationMS: 120000, isPaused: false, speed: 1, observedAt: start)
        XCTAssertFalse(anchor.isStale(at: start.advanced(by: .seconds(44))))
        XCTAssertTrue(anchor.isStale(at: start.advanced(by: .seconds(45))))
        XCTAssertEqual(anchor.position(at: start.advanced(by: .seconds(60))), 45000)
    }
}
