import Foundation
import PlaybackCore
import XCTest

final class CatalogTests: XCTestCase {
    let song = Recording(title: "Два + один", artist: "Свет & Тень", album: "Ночь", durationMS: 123400)

    func testRequestIsAnonymousAndEscapesMetadata() throws {
        let request = try XCTUnwrap(song.request)
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.host, "lrclib.net")
        XCTAssertEqual(url.scheme, "https")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertTrue(url.absoluteString.contains("%2B"))
        XCTAssertTrue(url.absoluteString.contains("%26"))
        XCTAssertTrue(url.absoluteString.contains("duration=123"))
        XCTAssertNil(Recording(title: " ", artist: "A", album: "B", durationMS: 2000).request)
    }

    func testOnlyMatchingTimedVersionIsShown() throws {
        let response = #"{"trackName":"ДВА + один","artistName":"Свет & Тень","albumName":"Ночь","duration":124,"instrumental":false,"syncedLyrics":"[00:01]Тест"}"#
        XCTAssertEqual(try song.lyrics(from: Data(response.utf8)).first?.text, "Тест")
        for (old, new) in [("ДВА", "ДВА (Live)"), ("Ночь", "День"), ("124", "128"), ("Тень", "Дождь"), ("false", "true"), ("[00:01]", "")] {
            let mismatch = response.replacingOccurrences(of: old, with: new)
            XCTAssertTrue(try song.lyrics(from: Data(mismatch.utf8)).isEmpty)
        }
    }

    func testTrackLinkOnlyExtractsNumericID() {
        XCTAssertEqual(Recording.trackID(from: "https://music.yandex.ru/album/12/track/34?utm_source=copy"), "34")
        XCTAssertEqual(Recording.trackID(from: "https://music.yandex.ru/track/42"), "42")
        XCTAssertNil(Recording.trackID(from: "https://music.yandex.ru.evil.example/track/42"))
        XCTAssertNil(Recording.trackID(from: "https://music.yandex.ru/album/42"))
    }
}
