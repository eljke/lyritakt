import Foundation
import PlaybackCore
import XCTest

final class YnisonTests: XCTestCase {
    func testRegistrationDeclaresInactiveControllerAndSendsNoCommand() throws {
        let request = try YnisonWire.registration(deviceID: "test")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(request.utf8)) as? [String: Any])
        XCTAssertEqual(Set(root.keys), ["rid", "activityInterceptionType", "playerActionTimestampMs", "updateFullState"])
        XCTAssertEqual(root["activityInterceptionType"] as? String, "DO_NOT_INTERCEPT_BY_DEFAULT")
        let full = try XCTUnwrap(root["updateFullState"] as? [String: Any])
        XCTAssertEqual(full["isCurrentlyActive"] as? Bool, false)
        let device = try XCTUnwrap(full["device"] as? [String: Any])
        let capabilities = try XCTUnwrap(device["capabilities"] as? [String: Any])
        XCTAssertEqual(capabilities["canBePlayer"] as? Bool, false)
    }

    func testRedirectRejectsOtherOriginsAndInjectsTicketOnlyIntoApprovedHost() throws {
        let reject = ["host.evil.example", "node.music.yandex.ru.evil.example", "node.music.yandex.ru@evil.example",
                      "a..music.yandex.ru", "node.music.yandex.ru:80", "x/music.yandex.ru"]
        for host in reject {
            XCTAssertThrowsError(try YnisonWire.redirect(from: redirectData(host: host)))
        }
        let redirect = try YnisonWire.redirect(from: redirectData(host: "node.music.yandex.ru"))
        let request = try YnisonWire.socketRequest(token: "synthetic-token", deviceID: "fixture", redirect: redirect)
        XCTAssertEqual(request.url?.host, "node.music.yandex.ru")
        XCTAssertEqual(request.url?.scheme, "wss")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "OAuth synthetic-token")
        let handshake = try XCTUnwrap(request.value(forHTTPHeaderField: "Sec-WebSocket-Protocol"))
        XCTAssertTrue(handshake.contains("Ynison-Redirect-Ticket"))
    }

    func testSelectsIOSWithoutMistakingActiveAndroidForPhone() throws {
        let anchorTime = ContinuousClock().now
        let state = try YnisonWire.state(from: fixture(), observedAt: anchorTime)
        XCTAssertEqual(state.track?.id, "11")
        XCTAssertEqual(state.phoneID(preferred: nil), "phone")
        XCTAssertEqual(state.activeID, "head-unit")
        XCTAssertNil(state.phoneID(preferred: "head-unit"))
        XCTAssertEqual(state.anchor?.position(at: anchorTime), 7000)
        XCTAssertEqual(state.anchor?.position(at: anchorTime.advanced(by: .seconds(2))), 9000)
    }

    func testAmbiguousAccountRequiresDeviceSelection() throws {
        let state = try YnisonWire.state(from: fixture(extraDevices: #", {"info":{"deviceId":"tablet","type":"IOS"}}"#),
                                         observedAt: ContinuousClock().now)
        XCTAssertNil(state.phoneID(preferred: nil))
        XCTAssertEqual(state.phoneID(preferred: "phone"), "phone")
        XCTAssertNil(state.phoneID(preferred: "missing"))
    }

    func testMissingProgressIsUnknownButExplicitZeroIsValid() throws {
        let frame = String(decoding: fixture(), as: UTF8.self)
        let missing = frame.replacingOccurrences(of: #""progressMs":"3000","#, with: "")
        let zero = frame.replacingOccurrences(of: #""progressMs":"3000""#, with: #""progressMs":"0""#)
        let now = ContinuousClock().now
        XCTAssertNil(try YnisonWire.state(from: Data(missing.utf8), observedAt: now).anchor)
        XCTAssertEqual(try YnisonWire.state(from: Data(zero.utf8), observedAt: now).anchor?.positionMS, 4000)
    }

    func testPauseAndStalePositionStayStill() {
        let time = ContinuousClock().now
        let paused = PlaybackAnchor(positionMS: 1000, durationMS: 50_000, isPaused: true, speed: 1, observedAt: time)
        XCTAssertEqual(paused.position(at: time.advanced(by: .seconds(8))), 1000)
        let playing = PlaybackAnchor(positionMS: 3000, durationMS: 80_000, isPaused: false, speed: 1, observedAt: time)
        let later = time.advanced(by: .seconds(60))
        XCTAssertTrue(playing.isStale(at: later))
        XCTAssertEqual(playing.position(at: later), 48_000)
    }

    func testDistinguishesAuthorizationRateLimitAndCorruptFrames() {
        let time = ContinuousClock().now
        let cases: [(String, YnisonFailure)] = [
            (#"{"error":{"grpc_code":16}}"#, .unauthorized),
            (#"{"error":{"http_code":"429"}}"#, .throttled(60)),
            (#"{}"#, .invalidResponse)
        ]
        for (frame, expectation) in cases {
            XCTAssertThrowsError(try YnisonWire.state(from: Data(frame.utf8), observedAt: time)) {
                XCTAssertEqual($0 as? YnisonFailure, expectation)
            }
        }
    }

    private func redirectData(host: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["host": host, "redirectTicket": "test-ticket", "sessionId": "123"])
    }

    private func fixture(extraDevices: String = "") -> Data {
        Data("""
        {
          "timestampMs":"1700000005000",
          "activeDeviceIdOptional":"head-unit",
          "devices":[{"info":{"deviceId":"phone","type":"IOS"}},
                     {"info":{"deviceId":"head-unit","type":"ANDROID"}}\(extraDevices)],
          "playerState":{
             "status":{"durationMs":"90000","progressMs":"3000","playbackSpeed":1,
                       "version":{"timestampMs":"1700000001000"}},
             "playerQueue":{"playableList":[{"playableId":"11","playableType":"TRACK","title":"Fixture"}]}
          }
        }
        """.utf8)
    }
}
