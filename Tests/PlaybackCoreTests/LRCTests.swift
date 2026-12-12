import Foundation
import PlaybackCore
import XCTest

final class LRCTests: XCTestCase {
    func testOffsetAppliesToAllTimestampsAndGroupsSimultaneousLines() throws {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: Self.self)
        #endif
        let url = try XCTUnwrap(bundle.url(forResource: "NightLights", withExtension: "lrc"))
        let data = try String(contentsOf: url, encoding: .utf8)
        let lines = try LRC.parse("\u{FEFF}" + data.replacingOccurrences(of: "\n", with: "\r\n"))
        XCTAssertEqual(lines.map(\.startMS), [0, 1150, 1900, 3023, 3900])
        XCTAssertEqual(lines.map(\.text), ["Свет погас", "Синий фонарь\nВторой голос", "Синий фонарь", "Город слушает", ""])
    }

    func testUntimedAndInvalidLinesLeaveNoCues() throws {
        XCTAssertEqual(try LRC.parse("Без метки\n[00:60]Ошибка\n[ti:Демо]"), [])
    }

    func testLineBoundariesAfterSeekBack() throws {
        let lines = try LRC.parse("[00:01]Раз\n[00:03]Два")
        XCTAssertNil(LRC.currentIndex(in: lines, at: 999))
        XCTAssertEqual(LRC.currentIndex(in: lines, at: 3000), 1)
        XCTAssertEqual(LRC.currentIndex(in: lines, at: 1000), 0)
    }

    func testOversizedInputIsRejected() {
        XCTAssertThrowsError(try LRC.parse(String(repeating: "a", count: LRC.byteLimit + 1)))
    }
}
