import Foundation
import XCTest
@testable import PlaybackCore

final class ReleaseStressTests: XCTestCase {
    func testTenThousandCuesAndDeterministicSeeks() throws {
        let text = (0..<10_000).map { i in
            String(format: "[%02d:%02d.%03d]Cue %d", i / 600, (i / 10) % 60, (i % 10) * 100, i)
        }.joined(separator: "\n")
        let lines = try LRC.parse(text)
        XCTAssertEqual(lines.count, 10_000)
        let now = ContinuousClock().now
        var state: UInt64 = 12345
        for _ in 0..<50_000 {
            state = state &* 6364136223846793005 &+ 1
            let position = Int((state >> 32) % 1_000_000)
            let anchor = PlaybackAnchor(positionMS: position, durationMS: 1_000_000,
                                        isPaused: true, speed: 1, observedAt: now)
            let frame = KaraokeFrame.make(lines: lines, anchor: anchor, offsetMS: 0, at: now)
            XCTAssertEqual(frame.index, position / 100)
            XCTAssertEqual(frame.current, "Cue \(position / 100)")
        }
    }

    func testRejectsExpandedTextAndMergedOversize() {
        let repeated = String(repeating: "[00:01.00]", count: 300) + String(repeating: "a", count: 10_000)
        XCTAssertThrowsError(try LRC.parse(repeated))
        let merged = "[00:01]" + String(repeating: "a", count: 10_000)
            + "\n[00:01]" + String(repeating: "b", count: 10_000)
        XCTAssertThrowsError(try LRC.parse(merged))
        let excessive = String(repeating: "[00:01]", count: LRC.cueLimit + 1) + "x"
        XCTAssertThrowsError(try LRC.parse(excessive))
    }

    func testInvalidAnchorsDoNotTrapOrRender() throws {
        let now = ContinuousClock().now
        let lyrics = try LRC.parse("[00:00]Test")
        let invalid = [
            PlaybackAnchor(positionMS: 0, durationMS: Int.max, isPaused: false, speed: 1, observedAt: now),
            PlaybackAnchor(positionMS: -1, durationMS: 1000, isPaused: true, speed: 1, observedAt: now),
            PlaybackAnchor(positionMS: 0, durationMS: 1000, isPaused: false, speed: .infinity, observedAt: now),
            PlaybackAnchor(positionMS: 0, durationMS: 1000, isPaused: false, speed: .nan, observedAt: now)
        ]
        for anchor in invalid {
            XCTAssertFalse(anchor.isValid)
            XCTAssertEqual(anchor.position(at: now), 0)
            XCTAssertTrue(anchor.isStale(at: now))
            XCTAssertEqual(KaraokeFrame.make(lines: lyrics, anchor: anchor, offsetMS: 0, at: now).phase, .disconnected)
        }
    }

    func testMalformedNumericTypesAreNotAccepted() throws {
        let now = ContinuousClock().now
        for status in [
            #"{"durationMs":true,"progressMs":0}"#,
            #"{"durationMs":10000,"progressMs":false}"#,
            #"{"durationMs":10000,"progressMs":0,"paused":1}"#,
            #"{"durationMs":10000,"progressMs":0,"playbackSpeed":true}"#,
            #"{"durationMs":10000,"progressMs":0,"playbackSpeed":-1}"#
        ] {
            let frame = "{\"playerState\":{\"status\":\(status)}}"
            XCTAssertNil(try YnisonWire.state(from: Data(frame.utf8), observedAt: now).anchor)
        }
    }

    func testHeaderCredentialValidation() throws {
        XCTAssertTrue(YnisonWire.validToken("synthetic-token"))
        for token in ["short", "token\r\nInjected: yes", "bad token", String(repeating: "a", count: 4097)] {
            XCTAssertFalse(YnisonWire.validToken(token))
            XCTAssertThrowsError(try YnisonWire.socketRequest(token: token, deviceID: "test", redirect: nil))
        }
    }

    func testCorruptedLocalRecordIsBounded() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("123.json")
        try Data(repeating: 65, count: LRC.byteLimit * 6 + 1025).write(to: file)
        let library = LyricsLibrary(directory: directory)
        XCTAssertThrowsError(try library.load(trackID: "123"))
        try Data(#"{"text":"untimed text","offsetMS":0}"#.utf8).write(to: file)
        XCTAssertThrowsError(try library.load(trackID: "123"))
    }

    func testLongRunningTimingMonitorStaysBounded() throws {
        let lines = try LRC.parse((0..<1000).map { i in
            String(format: "[%02d:%02d.000]Cue %d", i / 60, i % 60, i)
        }.joined(separator: "\n"))
        let now = ContinuousClock().now
        let anchor = PlaybackAnchor(positionMS: 0, durationMS: 1_001_000, isPaused: false, speed: 1, observedAt: now)
        var monitor = KaraokeTimingMonitor()
        for i in 0..<1000 {
            let frame = KaraokeFrame.make(lines: lines, anchor: anchor, offsetMS: 0,
                                          at: now.advanced(by: .milliseconds(i * 1000 + 25)),
                                          freshness: .seconds(2000))
            monitor.record(frame: frame, anchor: anchor, offsetMS: 0)
        }
        XCTAssertEqual(monitor.statistics.samples, 120)
        XCTAssertEqual(monitor.statistics.p95MS, 25)
        XCTAssertEqual(monitor.statistics.skippedCues, 0)
    }
}
