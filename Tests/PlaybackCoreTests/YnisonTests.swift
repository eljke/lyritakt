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

    func testProductionRedirectAndStateUseSnakeCase() throws {
        let redirect = try YnisonWire.redirect(from: Data(
            #"{"host":"node.music.yandex.ru","redirect_ticket":"fixture","session_id":"123"}"#.utf8
        ))
        let request = try YnisonWire.socketRequest(token: "synthetic-token", deviceID: "observer", redirect: redirect)
        XCTAssertEqual(request.url?.host, "node.music.yandex.ru")
        let time = ContinuousClock().now
        let state = try YnisonWire.state(from: Data("""
        {
          "timestamp_ms":"1700000005000",
          "active_device_id_optional":"phone",
          "devices":[{"info":{"device_id":"phone","type":"IOS"}},
                     {"info":{"device_id":"offline","type":3},"is_offline":true},
                     {"info":{"device_id":"browser","type":"WEB"}}],
          "player_state":{
            "status":{"duration_ms":"90000","progress_ms":"3000","playback_speed":1.5,
                      "version":{"timestamp_ms":"1700000001000"}},
            "player_queue":{"playable_list":[{"playable_id":"11","playable_type":"TRACK","title":"Fixture"}]}
          }
        }
        """.utf8), observedAt: time)
        XCTAssertEqual(state.devices.count, 3)
        XCTAssertEqual(state.activeID, "phone")
        XCTAssertEqual(state.phoneID(preferred: nil), "phone")
        XCTAssertNil(state.phoneID(preferred: "offline"))
        XCTAssertEqual(state.track?.id, "11")
        XCTAssertEqual(state.anchor?.position(at: time.advanced(by: .seconds(2))), 12000)
    }

    func testProductionIdleStateKeepsDeviceWithoutInventingAnActivePlayer() throws {
        let state = try YnisonWire.state(from: Data("""
        {
          "devices":[{"info":{"device_id":"phone","type":"IOS"}}],
          "player_state":{"status":{"paused":true}}
        }
        """.utf8), observedAt: ContinuousClock().now)
        XCTAssertEqual(state.phoneID(preferred: nil), "phone")
        XCTAssertNil(state.activeID)
        XCTAssertNil(state.anchor)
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

    func testFreshPhoneStatusCanIdentifyPlaybackWithoutActiveDevice() throws {
        let frame = String(decoding: fixture(), as: UTF8.self)
            .replacingOccurrences(of: #""activeDeviceIdOptional":"head-unit","#, with: "")
            .replacingOccurrences(of: #""version":{"timestampMs""#, with: #""version":{"device_id":"phone","timestampMs""#)
        func decode(_ json: String) throws -> YnisonWire.State {
            try YnisonWire.state(from: Data(json.utf8), observedAt: ContinuousClock().now)
        }
        let state = try decode(frame)
        XCTAssertEqual(state.activeID, "phone")
        XCTAssertEqual(state.anchor?.positionMS, 7000)
        XCTAssertNil(try decode(frame.replacingOccurrences(of: "1700000001000", with: "1699999960000")).activeID)
        XCTAssertNil(try decode(frame.replacingOccurrences(of: "1700000001000", with: "1700000006000")).activeID)
        XCTAssertNil(try decode(frame.replacingOccurrences(of: #""type":"IOS"}"#, with: #""type":"IOS"},"isOffline":true"#)).activeID)
        XCTAssertNil(try decode(frame.replacingOccurrences(of: #""progressMs":"3000","#, with: "")).activeID)
        let explicit = frame.replacingOccurrences(of: #""devices":"#, with: #""activeDeviceIdOptional":"head-unit","devices":"#)
        XCTAssertEqual(try decode(explicit).activeID, "head-unit")
    }

    func testOfflineQueueOnlyOffersManualSearch() throws {
        let frame = String(decoding: fixture(), as: UTF8.self)
            .replacingOccurrences(of: #""activeDeviceIdOptional":"head-unit","#, with: "")
            .replacingOccurrences(of: #""type":"IOS"}"#, with: #""type":"IOS"},"isOffline":true"#)
        func decode(_ json: String) throws -> YnisonWire.State {
            try YnisonWire.state(from: Data(json.utf8), observedAt: ContinuousClock().now)
        }
        let state = try decode(frame)
        XCTAssertNil(state.activeID)
        XCTAssertNil(state.phoneID(preferred: nil))
        XCTAssertEqual(state.queueSearchLink, "https://music.yandex.ru/track/11")
        XCTAssertNil(try decode(frame.replacingOccurrences(of: "11", with: "../22")).queueSearchLink)
        XCTAssertNil(try YnisonWire.state(from: fixture(), observedAt: ContinuousClock().now).queueSearchLink)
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

    func testDiagnosticKeepsHandshakeStageAndStatus() {
        let auth = YnisonDiagnostic.handshake(.redirect, httpStatus: 403, retryAfter: nil)
        XCTAssertEqual(auth.stage, .redirect)
        XCTAssertEqual(auth.reason, .http(403))
        XCTAssertEqual(auth.failure, .unauthorized)
        let limited = YnisonDiagnostic.handshake(.registration, httpStatus: 429, retryAfter: "17")
        XCTAssertEqual(limited.reason, .http(429))
        XCTAssertEqual(limited.failure, .throttled(17))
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
