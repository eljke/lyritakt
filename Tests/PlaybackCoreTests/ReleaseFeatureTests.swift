import XCTest
@testable import PlaybackCore

final class ReleaseFeatureTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 0)

    func testPriorityAndConsent() {
        XCTAssertEqual(LyricsSource.choose(local: true, original: true, consent: true), .local)
        XCTAssertEqual(LyricsSource.choose(local: false, original: true, consent: true), .yandex)
        XCTAssertEqual(LyricsSource.choose(local: false, original: false, consent: true), .lrclib)
        XCTAssertEqual(LyricsSource.choose(local: false, original: false, consent: false), .none)
    }

    func testResponsePolicy() throws {
        for code in [401, 403] { XCTAssertEqual(LyricsFailure.http(code), .denied) }
        XCTAssertEqual(LyricsFailure.http(404), .missing)
        XCTAssertEqual(LyricsFailure.http(429), .limited)
        XCTAssertEqual(LyricsFailure.http(503), .unavailable)
        XCTAssertEqual(RetryDelay.seconds("124", now: now), 124)
        XCTAssertEqual(RetryDelay.seconds("Thu, 01 Jan 1970 00:03:00 GMT", now: now), 180)
        XCTAssertEqual(RetryDelay.seconds("nan", now: now), 60)
    }

    func testOriginalRequiresExactRecordAndTimedText() throws {
        let access = OriginalLinkPolicy(hosts: ["cdn.example.org"])
        let link = "https://cdn.example.org/file"
        XCTAssertThrowsError(try access.check(Data("bad".utf8), id: "1", now: now))
        for url in ["http://cdn.example.org/f", "https://cdn.example.org.evil/f", "https://a@cdn.example.org/f", "https://cdn.example.org:9/f"] {
            XCTAssertThrowsError(try access.validate(url, expires: now.addingTimeInterval(10), now: now))
        }
        XCTAssertThrowsError(try access.validate(link, expires: now, now: now))
        let body = Data(#"{"result":{"downloadUrl":"https://cdn.example.org/file","trackId":"1"}}"#.utf8)
        XCTAssertThrowsError(try access.check(body, id: "2", now: now))
        XCTAssertEqual(try access.check(body, id: "1", now: now).absoluteString, link)
        XCTAssertThrowsError(try access.lines(Data("plain".utf8)))
        XCTAssertThrowsError(try access.lines(Data(count: LRC.byteLimit + 1)))
        XCTAssertEqual(try access.lines(Data("[00:01]Тест".utf8)).first?.startMS, 1000)
    }

    func testUnavailableProviderDoesNotRequestCredentials() async {
        do {
            _ = try await YandexLyricsProvider().lines(id: "123")
            XCTFail("No authorized transport")
        } catch { XCTAssertEqual(error as? LyricsFailure, .disabled) }
    }

    func testPaletteAndContrast() throws {
        XCTAssertNil(ArtworkPalette(average: "invalid", accent: nil))
        XCTAssertNil(ArtworkPalette(average: nil, accent: nil))
        for hex in ["#ffffff", "#000000", "#ff0000", "#00ff00", "#0000FF"] {
            let palette = try XCTUnwrap(ArtworkPalette(average: hex, accent: "#444444"))
            XCTAssertGreaterThanOrEqual(palette.contrast, 4.5)
        }
        XCTAssertNil(ArtworkPalette(rgba: [0,0,0,0]))
        let red = try XCTUnwrap(ArtworkPalette(rgba: [255,0,0,255,0,0,0,0]))
        XCTAssertGreaterThan(red.background.red, red.background.blue)
    }
}
