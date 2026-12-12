import Foundation
import PlaybackCore
import XCTest

final class LibraryTests: XCTestCase {
    func testReopenTrackByIDAndForgetIt() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = LyricsLibrary(directory: directory)
        try library.save("[00:01]Тест", trackID: "123", offsetMS: 750)
        let reopened = LyricsLibrary(directory: directory)
        XCTAssertNil(try reopened.load(trackID: "1234"))
        let saved = try XCTUnwrap(reopened.load(trackID: "123"))
        XCTAssertEqual(saved.lines.first?.text, "Тест")
        XCTAssertEqual(saved.offsetMS, 750)
        try reopened.removeAll()
        XCTAssertNil(try library.load(trackID: "123"))
    }

    func testBadReplacementPreservesOriginal() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = LyricsLibrary(directory: directory)
        try library.save("[00:01]Тест", trackID: "1", offsetMS: -500)
        XCTAssertThrowsError(try library.save("broken", trackID: "1", offsetMS: 0))
        XCTAssertThrowsError(try library.save("[00:01]Test", trackID: "../escape", offsetMS: 0))
        XCTAssertEqual(try library.load(trackID: "1")?.offsetMS, -500)
    }
}
