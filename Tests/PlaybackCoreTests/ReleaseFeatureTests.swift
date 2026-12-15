import XCTest
@testable import PlaybackCore

final class ReleaseFeatureTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 0)

    func testLateResultsAreBoundToOnePlaybackSession() {
        let session = UUID(), revision = UUID()
        let current = RecordingRequest(session: session, revision: revision, trackID: "42", consent: true)
        XCTAssertTrue(current.accepts(session: session, revision: revision, trackID: "42", consent: true))
        XCTAssertFalse(current.accepts(session: session, revision: UUID(), trackID: "42", consent: true))
        XCTAssertFalse(current.accepts(session: UUID(), revision: revision, trackID: "42", consent: true))
        XCTAssertFalse(current.accepts(session: session, revision: revision, trackID: nil, consent: true))
        XCTAssertFalse(current.accepts(session: session, revision: revision, trackID: "43", consent: true))
        XCTAssertFalse(current.accepts(session: session, revision: revision, trackID: "42", consent: false))
    }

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

    func testAuthorizedDownloadAndMissingLRC() async throws {
        let policy = OriginalLinkPolicy(hosts: ["cdn.example.org"])
        let provider = YandexLyricsProvider(access: .init(policy: policy, requestLRC: { id in
            if id == "2" { return Data(#"{"result":{}}"#.utf8) }
            return Data(#"{"result":{"downloadUrl":"https://cdn.example.org/song","trackId":"1"}}"#.utf8)
        }, downloadWithoutCredentials: { url in
            XCTAssertEqual(url.absoluteString, "https://cdn.example.org/song")
            return Data("[00:02.30]Пример".utf8)
        }))
        let lines = try await provider.lines(id: "1")
        XCTAssertEqual(lines.first?.startMS, 2300)
        do {
            _ = try await provider.lines(id: "2")
            XCTFail("Missing LRC must allow a consented fallback")
        } catch { XCTAssertEqual(error as? LyricsFailure, .missing) }
    }

    func testCancellationAndTimeoutSkipDownload() async {
        let provider = YandexLyricsProvider(access: .init(policy: .init(hosts: []), requestLRC: { id in
            if id == "1" { throw URLError(.timedOut) }
            try await Task.sleep(for: .seconds(5))
            return Data()
        }, downloadWithoutCredentials: { _ in
            XCTFail("Unexpected download")
            return Data()
        }))
        do {
            _ = try await provider.lines(id: "1")
            XCTFail("Expected timeout")
        } catch { XCTAssertEqual((error as? URLError)?.code, .timedOut) }
        let task = Task { try await provider.lines(id: "2") }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch { XCTAssertTrue(error is CancellationError) }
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
