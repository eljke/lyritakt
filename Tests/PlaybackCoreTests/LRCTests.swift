import Foundation
import PlaybackCore
import XCTest

final class LRCTests: XCTestCase {
    func testOffsetAppliesToAllTimestampsAndGroupsSimultaneousLines() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "NightLights", withExtension: "lrc"))
        let data = try String(contentsOf: url, encoding: .utf8)
        let lines = try LRC.parse("\u{FEFF}" + data.replacingOccurrences(of: "\n", with: "\r\n"))
        XCTAssertEqual(lines.map(\.startMS), [0, 1150, 1900, 3023, 3900])
        XCTAssertEqual(lines.map(\.text), ["Свет погас", "Синий фонарь\nВторой голос", "Синий фонарь", "Город слушает", ""])
    }

    func testUntimedAndInvalidLinesLeaveNoCues() throws {
        XCTAssertEqual(try LRC.parse("Без метки\n[00:60]Ошибка\n[ti:Демо]"), [])
    }
}
