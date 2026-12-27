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

    func testSearchFallbackAcceptsSameRecordingFromAnotherAlbum() throws {
        let request = try XCTUnwrap(song.searchRequest)
        XCTAssertEqual(request.url?.path, "/api/search")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertFalse(request.url?.absoluteString.contains("album_name") ?? true)
        let response = #"[{"trackName":"ДВА + один","artistName":"Свет & Тень","albumName":"Сборник","duration":126,"instrumental":false,"syncedLyrics":"[00:01]Тест"}]"#
        XCTAssertEqual(try song.searchLyrics(from: Data(response.utf8)).first?.text, "Тест")
        for (old, new) in [("ДВА", "ДВА (Live)"), ("Тень", "Дождь"), ("126", "130"), ("false", "true")] {
            XCTAssertTrue(try song.searchLyrics(from: Data(response.replacingOccurrences(of: old, with: new).utf8)).isEmpty)
        }
    }

    func testSearchFallbackRejectsAmbiguousTimedLyrics() throws {
        let response = #"[{"trackName":"Два + один","artistName":"Свет & Тень","albumName":"A","duration":124,"instrumental":false,"syncedLyrics":"[00:01]Тест"},{"trackName":"Два + один","artistName":"Свет & Тень","albumName":"B","duration":124,"instrumental":false,"syncedLyrics":"[00:02]Тест"}]"#
        XCTAssertTrue(try song.searchLyrics(from: Data(response.utf8)).isEmpty)
    }

    func testSharedSongStripsTrackingAndRejectsAmbiguousInput() {
        let link = "https://music.yandex.ru/album/11/track/42?utm_source=share#part"
        let clean = "https://music.yandex.ru/track/42"
        XCTAssertEqual(Recording.sharedTrackLink(link), clean)
        XCTAssertEqual(Recording.sharedTrackLink("Песня — Исполнитель\n" + link), clean)
        XCTAssertEqual(Recording.sharedTrackLink(link + " " + clean), clean)
        XCTAssertNil(Recording.sharedTrackLink(link + " https://music.yandex.ru/track/43"))
        XCTAssertNil(Recording.sharedTrackLink("https://music.yandex.ru.example/track/42"))
        XCTAssertNil(Recording.sharedTrackLink("https://music.yandex.ru/album/42"))
        XCTAssertNil(Recording.sharedTrackLink("https://user@music.yandex.ru/track/42"))
    }

    func testTrackLinkOnlyExtractsNumericID() {
        XCTAssertEqual(Recording.trackID(from: "https://music.yandex.ru/album/12/track/34?utm_source=copy"), "34")
        XCTAssertEqual(Recording.trackID(from: "https://music.yandex.ru/track/42"), "42")
        XCTAssertNil(Recording.trackID(from: "https://music.yandex.ru.evil.example/track/42"))
        XCTAssertNil(Recording.trackID(from: "https://music.yandex.ru/album/42"))
    }
}
