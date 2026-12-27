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
        XCTAssertEqual(capabilities["canBeRemoteController"] as? Bool, true)
        XCTAssertNotNil(device["volumeInfo"] as? [String: Any])
    }

    func testMobileObserverIdentityMatchesHandshakeAndRegistration() throws {
        for profile in [YnisonWire.ObserverProfile.mobile, .web] {
            let redirect = try YnisonWire.redirect(from: redirectData(host: "node.music.yandex.ru"))
            for destination in [nil, redirect] {
                let request = try YnisonWire.socketRequest(token: "synthetic-token", deviceID: "observer",
                                                           redirect: destination, profile: profile)
                let header = try XCTUnwrap(request.value(forHTTPHeaderField: "Sec-WebSocket-Protocol"))
                let encoded = try XCTUnwrap(header.components(separatedBy: ", ").last?.removingPercentEncoding)
                let envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(encoded.utf8)) as? [String: String])
                let detail = try XCTUnwrap(envelope["Ynison-Device-Info"])
                let identity = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(detail.utf8)) as? [String: String])
                XCTAssertEqual(identity["type"], profile == .mobile ? "2" : "1")
                XCTAssertEqual(identity["app_name"], profile == .mobile ? "ru.yandex.music" : "yandex-music")
                XCTAssertEqual(envelope["Ynison-Device-Id"], "observer")
            }
            let body = try YnisonWire.registration(deviceID: "observer", profile: profile)
            let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
            let full = try XCTUnwrap(root["updateFullState"] as? [String: Any])
            let device = try XCTUnwrap(full["device"] as? [String: Any])
            let info = try XCTUnwrap(device["info"] as? [String: Any])
            XCTAssertEqual(info["type"] as? String, profile == .mobile ? "ANDROID" : "WEB")
            XCTAssertEqual(info["appName"] as? String, profile == .mobile ? "ru.yandex.music" : "yandex-music")
            XCTAssertEqual(info["appVersion"] as? String, profile == .mobile ? "2026.11.1" : nil)
            XCTAssertEqual(full["isCurrentlyActive"] as? Bool, false)
            let capabilities = try XCTUnwrap(device["capabilities"] as? [String: Any])
            XCTAssertEqual(capabilities["canBePlayer"] as? Bool, false)
        }
    }

    func testSolePhoneCanBeResolvedWhenServerOmitsActiveIDAndFrameTimestamp() throws {
        let data = Data("""
        {
          "devices":[{"info":{"device_id":"phone","type":"IOS"}},
                     {"info":{"device_id":"observer","type":"ANDROID"},"capabilities":{"can_be_player":false}}],
          "player_state":{
            "status":{"duration_ms":"90000","progress_ms":"3000",
                      "version":{"timestamp_ms":"1700000001000"}},
            "player_queue":{"playable_list":[{"playable_id":"11","playable_type":"TRACK"}]}
          }
        }
        """.utf8)
        let time = ContinuousClock().now
        let now = 1_700_000_005_000
        let state = try YnisonWire.state(from: data, observedAt: time, receivedAtMS: now)
        XCTAssertEqual(state.playbackPhoneID(preferred: nil, nowMS: now), "phone")
        XCTAssertNil(state.playbackPhoneID(preferred: "other", nowMS: now))
        XCTAssertFalse(try XCTUnwrap(state.anchor).isPaused)
        XCTAssertEqual(state.anchor?.position(at: time.advanced(by: .seconds(2))), 9000)
        XCTAssertFalse(state.isObserverEcho(deviceID: "observer"))
    }

    func testObserverRegistrationCannotBeMistakenForPlayback() throws {
        let echo = try statusFixture(author: "observer", active: "phone")
        XCTAssertTrue(echo.isObserverEcho(deviceID: "observer"))
        let actual = try statusFixture(author: "phone", active: "phone")
        XCTAssertFalse(actual.isObserverEcho(deviceID: "observer"))
    }

    func testControllerAuthorshipDoesNotOverrideKnownIOSQueue() throws {
        let data = Data("""
        {
          "timestamp_ms":"1700000005000",
          "devices":[{"info":{"device_id":"phone","type":"IOS"}},
                     {"info":{"device_id":"remote","type":"WEB"},"capabilities":{"can_be_player":false}}],
          "player_state":{
            "status":{"duration_ms":"90000","progress_ms":"3000","paused":true,
                      "version":{"device_id":"remote","timestamp_ms":"1700000001000"}},
            "player_queue":{"version":{"device_id":"phone","timestamp_ms":"1700000001000"},
                            "playable_list":[{"playable_id":"11","playable_type":"TRACK"}]}
          }
        }
        """.utf8)
        let time = ContinuousClock().now
        let state = try YnisonWire.state(from: data, observedAt: time)
        XCTAssertEqual(state.playbackPhoneID(preferred: nil, nowMS: 1_700_000_005_000), "phone")
        XCTAssertTrue(try XCTUnwrap(state.anchor).isPaused)
        XCTAssertEqual(state.anchor?.position(at: time.advanced(by: .seconds(2))), 3000)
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
            #"{ "host":"node.music.yandex.ru","redirect_ticket":"fixture","session_id":"123"}"#.utf8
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
        XCTAssertEqual(state.confirmedPhoneID(preferred: nil, nowMS: 1700000005000), "phone")
        XCTAssertEqual(state.anchor?.positionMS, 7000)
        XCTAssertNil(try decode(frame.replacingOccurrences(of: "1700000001000", with: "1699999960000")).confirmedPhoneID(preferred: nil, nowMS: 1700000005000))
        XCTAssertNil(try decode(frame.replacingOccurrences(of: "1700000001000", with: "1700000006000")).confirmedPhoneID(preferred: nil, nowMS: 1700000005000))
        XCTAssertNil(try decode(frame.replacingOccurrences(of: #""type":"IOS"}"#, with: #""type":"IOS"},"isOffline":true"#)).confirmedPhoneID(preferred: nil, nowMS: 1700000005000))
        XCTAssertNil(try decode(frame.replacingOccurrences(of: #""progressMs":"3000","#, with: "")).confirmedPhoneID(preferred: nil, nowMS: 1700000005000))
        let explicit = frame.replacingOccurrences(of: #""devices":"#, with: #""activeDeviceIdOptional":"head-unit","devices":"#)
        XCTAssertEqual(try decode(explicit).activeID, "head-unit")
        XCTAssertNil(try decode(explicit).confirmedPhoneID(preferred: nil, nowMS: 1700000005000))
    }

    func testOfflineQueueOnlyOffersManualSearch() throws {
        let frame = String(decoding: fixture(), as: UTF8.self)
            .replacingOccurrences(of: #""activeDeviceIdOptional":"head-unit","#, with: "")
            .replacingOccurrences(of: #""type":"IOS"}"#, with: #""type":"IOS"},"isOffline":true"#)
        func decode(_ json: String) throws -> YnisonWire.State {
            try YnisonWire.state(from: Data(json.utf8), observedAt: ContinuousClock().now)
        }
        let state = try decode(frame)
        XCTAssertNil(state.confirmedPhoneID(preferred: nil, nowMS: 1700000005000))
        XCTAssertNil(state.phoneID(preferred: nil))
        XCTAssertEqual(state.queueSearchLink, "https://music.yandex.ru/track/11")
        XCTAssertNil(try decode(frame.replacingOccurrences(of: "11", with: "../22")).queueSearchLink)
        XCTAssertNil(try YnisonWire.state(from: fixture(), observedAt: ContinuousClock().now).queueSearchLink)
    }

    func testOmittedProtoProgressDefaultsToZero() throws {
        let frame = String(decoding: fixture(), as: UTF8.self)
            .replacingOccurrences(of: #""version":{"timestampMs""#, with: #""version":{"deviceId":"head-unit","timestampMs""#)
        let missing = frame.replacingOccurrences(of: #""progressMs":"3000","#, with: "")
        let zero = frame.replacingOccurrences(of: #""progressMs":"3000""#, with: #""progressMs":"0""#)
        let now = ContinuousClock().now
        XCTAssertEqual(try YnisonWire.state(from: Data(missing.utf8), observedAt: now).anchor?.positionMS, 4000)
        XCTAssertEqual(try YnisonWire.state(from: Data(zero.utf8), observedAt: now).anchor?.positionMS, 4000)
    }

    func testActivePhoneIsSelectedAmongMultipleIOSDevices() throws {
        let data = String(decoding: fixture(extraDevices: #", {"info":{"deviceId":"tablet","type":"IOS"}}"#), as: UTF8.self)
            .replacingOccurrences(of: #""activeDeviceIdOptional":"head-unit""#, with: #""activeDeviceIdOptional":"phone""#)
        let state = try YnisonWire.state(from: Data(data.utf8), observedAt: ContinuousClock().now)
        XCTAssertEqual(state.phoneID(preferred: nil), "phone")
        XCTAssertEqual(state.phoneID(preferred: "tablet"), "tablet")
        XCTAssertTrue(state.activeDeviceKnown)
    }

    func testKeepAliveParametersAndBounds() throws {
        let valid = Data(#"{"host":"node.music.yandex.ru","redirect_ticket":"fixture","session_id":"123","keep_alive_params":{"keep_alive_time_seconds":15,"keep_alive_timeout_seconds":8}}"#.utf8)
        let redirect = try YnisonWire.redirect(from: valid)
        XCTAssertEqual(redirect.keepAliveSeconds, 15)
        XCTAssertEqual(redirect.keepAliveTimeoutSeconds, 8)
        let invalid = Data(#"{"host":"node.music.yandex.ru","redirectTicket":"fixture","sessionId":"123","keepAliveParams":{"keepAliveTimeSeconds":-1,"keepAliveTimeoutSeconds":99999}}"#.utf8)
        let fallback = try YnisonWire.redirect(from: invalid)
        XCTAssertEqual(fallback.keepAliveSeconds, 20)
        XCTAssertEqual(fallback.keepAliveTimeoutSeconds, 20)
    }

    func testNoActiveDeviceDoesNotEraseQueueEvidence() throws {
        let frame = String(decoding: fixture(), as: UTF8.self)
            .replacingOccurrences(of: #""activeDeviceIdOptional":"head-unit","#, with: "")
        let state = try YnisonWire.state(from: Data(frame.utf8), observedAt: ContinuousClock().now)
        XCTAssertNil(state.activeID)
        XCTAssertFalse(state.activeDeviceKnown)
        XCTAssertEqual(state.queueItemCount, 1)
        XCTAssertTrue(state.hasStatus)
        XCTAssertNotNil(state.track)
        XCTAssertNotNil(state.anchor)
    }

    func testOfflinePhoneCanBeResolvedFromFreshStatusWithoutActiveID() throws {
        let state = try statusFixture()
        XCTAssertEqual(state.statusSource, "iOS")
        XCTAssertEqual(state.statusAgeMS, 4_000)
        XCTAssertEqual(state.playbackPhoneID(preferred: nil, nowMS: 1_700_000_005_000), "phone")
        XCTAssertEqual(state.playbackPhoneID(preferred: "phone", nowMS: 1_700_000_005_000), "phone")
        XCTAssertNil(state.playbackPhoneID(preferred: "other", nowMS: 1_700_000_005_000))
        XCTAssertNil(state.playbackPhoneID(preferred: nil, nowMS: 1_700_001_005_000))
    }

    func testFallbackRejectsOtherAuthorStaleTrackAndExplicitOtherActiveDevice() throws {
        let now = 1_700_000_005_000
        XCTAssertNil(try statusFixture(author: "head-unit").playbackPhoneID(preferred: nil, nowMS: now))
        XCTAssertNil(try statusFixture(author: "unknown").playbackPhoneID(preferred: nil, nowMS: now))
        XCTAssertNil(try statusFixture(updated: 1_699_999_800_000).playbackPhoneID(preferred: nil, nowMS: now))
        XCTAssertNil(try statusFixture(active: "head-unit").playbackPhoneID(preferred: nil, nowMS: now))
        XCTAssertEqual(try statusFixture(active: "phone").playbackPhoneID(preferred: nil, nowMS: now), "phone")
    }

    private func statusFixture(author: String = "phone", updated: Int = 1_700_000_001_000,
                               active: String = "") throws -> YnisonWire.State {
        let data = String(decoding: fixture(), as: UTF8.self)
            .replacingOccurrences(of: #""activeDeviceIdOptional":"head-unit""#, with: #""activeDeviceIdOptional":"\#(active)""#)
            .replacingOccurrences(of: #"{"info":{"deviceId":"phone","type":"IOS"}}"#, with: #"{"info":{"deviceId":"phone","type":"IOS"},"isOffline":true}"#)
            .replacingOccurrences(of: #""version":{"timestampMs":"1700000001000"}"#,
                                  with: #""version":{"timestampMs":"\#(updated)","deviceId":"\#(author)"}"#)
        return try YnisonWire.state(from: Data(data.utf8), observedAt: ContinuousClock().now)
    }

    func testAnyDeviceModeAcceptsQueueWithoutActiveDevice() throws {
        let frame = String(decoding: fixture(), as: UTF8.self)
            .replacingOccurrences(of: #""activeDeviceIdOptional":"head-unit","#, with: "")
        let state = try YnisonWire.state(from: Data(frame.utf8), observedAt: ContinuousClock().now)
        let now = 1_700_000_005_000
        XCTAssertNil(state.playbackSourceID(preferred: nil, nowMS: now))
        XCTAssertEqual(state.playbackSourceID(preferred: "phone", nowMS: now, anyDevice: true), "ynison-account")
        let android = try statusFixture(author: "head-unit", active: "head-unit")
        XCTAssertNil(android.playbackSourceID(preferred: nil, nowMS: now))
        XCTAssertEqual(android.playbackSourceID(preferred: nil, nowMS: now, anyDevice: true), "ynison-account")
    }

    func testAnyDeviceModeStillNeedsValidTrackAndPosition() throws {
        let state = try YnisonWire.state(from: Data(#"{"devices":[],"playerState":{"status":{"paused":true}}}"#.utf8),
                                         observedAt: ContinuousClock().now)
        XCTAssertNil(state.playbackSourceID(preferred: nil, nowMS: 1_700_000_005_000, anyDevice: true))
    }

    func testPassivePauseResumeSequenceWithIdenticalRawPauseFlag() throws {
        let start = ContinuousClock().now
        var tracker = YnisonWire.AccountPlaybackTracker()
        let first = try pausedAccountFrame(position: 1000, version: 1000, at: start)
        XCTAssertEqual(tracker.resolve(first)?.isPaused, true)
        XCTAssertEqual(tracker.confidence, .unknown)
        let resumeTime = start.advanced(by: .seconds(2))
        let resumed = try pausedAccountFrame(position: 1000, version: 3000, at: resumeTime)
        XCTAssertEqual(tracker.resolve(resumed)?.isPaused, false)
        XCTAssertEqual(tracker.confidence, .inferred)
        let duplicate = try pausedAccountFrame(position: 1000, version: 3000, at: resumeTime.advanced(by: .seconds(1)))
        XCTAssertEqual(tracker.resolve(duplicate)?.positionMS, 2000)
        let paused = try pausedAccountFrame(position: 5000, version: 7000, at: start.advanced(by: .seconds(6)))
        XCTAssertEqual(tracker.resolve(paused)?.isPaused, true)
        XCTAssertEqual(tracker.confidence, .inferred)
    }

    func testPartialFramesPreserveQueueAndStatusAndClearDisconnectOwnership() throws {
        var accumulator = YnisonWire.StateAccumulator()
        let start = ContinuousClock().now
        func ingest(_ json: String, at time: ContinuousClock.Instant) throws -> YnisonWire.State {
            try XCTUnwrap(accumulator.ingest(Data(json.utf8), observerID: "observer", observedAt: time))
        }
        let initial = try ingest(String(decoding: fixture(), as: UTF8.self), at: start)
        XCTAssertNotNil(initial.track)
        let updated = try ingest(#"{"player_state":{"status":{"duration_ms":90000,"progress_ms":7000,"paused":true,"version":{"device_id":"head-unit","timestamp_ms":1700000006000}}}}"#, at: start.advanced(by: .seconds(1)))
        XCTAssertEqual(updated.track?.id, initial.track?.id)
        XCTAssertEqual(updated.activeID, initial.activeID)
        XCTAssertEqual(updated.anchor?.isPaused, true)
        let echo = try ingest(#"{"playerState":{"status":{"paused":true,"version":{"deviceId":"observer"}}}}"#, at: start.advanced(by: .seconds(2)))
        XCTAssertEqual(echo.anchor?.positionMS, 7000)
        let devices = try ingest(#"{"devices":[]}"#, at: start.advanced(by: .seconds(3)))
        XCTAssertEqual(devices.track?.id, initial.track?.id)
        XCTAssertEqual(devices.anchor?.positionMS, 7000)
        let disconnect = try ingest(#"{"player_state":{"status":{"duration_ms":90000,"progress_ms":8000,"paused":true,"version":{"device_id":"server-paused-on-active-device-disconnecting"}}}}"#, at: start.advanced(by: .seconds(4)))
        XCTAssertNil(disconnect.activeID)
        XCTAssertTrue(disconnect.isServerDisconnect)
    }

    func testDeviceUpdatesCannotRefreshPlaybackOrMoveItToAnotherPhone() throws {
        var stream = YnisonWire.StateAccumulator()
        let start = ContinuousClock().now
        func receive(_ data: Data, _ seconds: Int) throws -> YnisonWire.State {
            try XCTUnwrap(stream.ingest(data, observerID: "observer", observedAt: start.advanced(by: .seconds(seconds))))
        }
        let initial = try receive(fixture(), 0)
        let roster = try receive(Data(#"{"devices":[]}"#.utf8), 3)
        XCTAssertEqual(roster.anchor, initial.anchor)
        XCTAssertEqual(roster.anchor?.position(at: start.advanced(by: .seconds(3))), 10000)
        let repeatFrame = try receive(fixture(), 46)
        XCTAssertTrue(try XCTUnwrap(repeatFrame.anchor).isStale(at: start.advanced(by: .seconds(46))))
        let switched = try receive(Data(#"{"active_device_id_optional":"phone"}"#.utf8), 47)
        XCTAssertNil(switched.anchor)
        XCTAssertEqual(switched.track?.id, "11")
        let seek = try receive(Data(#"{"player_state":{"status":{"duration_ms":90000,"progress_ms":1500,"paused":true}}}"#.utf8), 48)
        XCTAssertEqual(seek.anchor?.positionMS, 1500)
        XCTAssertEqual(seek.anchor?.isPaused, true)
    }

    func testActivePlaybackRefreshIsIndependentOfRosterTraffic() throws {
        var stream = YnisonWire.StateAccumulator()
        let start = ContinuousClock().now
        _ = try stream.ingest(fixture(), observerID: "observer", observedAt: start)
        let later = start.advanced(by: .seconds(30))
        _ = try stream.ingest(Data(#"{"devices":[]}"#.utf8), observerID: "observer", observedAt: later)
        XCTAssertLessThan(stream.receiveTimeout(at: later) + .seconds(5), .seconds(15))
        XCTAssertGreaterThan(stream.receiveTimeout(at: later), .zero)
        XCTAssertEqual(stream.receiveTimeout(at: start.advanced(by: .seconds(45))), .zero)
        let paused = Data(#"{"player_state":{"status":{"duration_ms":90000,"progress_ms":32000,"paused":true}}}"#.utf8)
        _ = try stream.ingest(paused, observerID: "observer", observedAt: later)
        XCTAssertEqual(stream.receiveTimeout(at: later), .seconds(120))
    }

    func testInterruptedQueueCannotTriggerFalseResume() throws {
        var tracker = YnisonWire.AccountPlaybackTracker()
        let start = ContinuousClock().now
        _ = tracker.resolve(try pausedAccountFrame(position: 1000, version: 1000, at: start))
        let changed = try YnisonWire.state(from: Data(#"{"player_state":{"player_queue":{"playable_list":[{"playable_id":"12","playable_type":"TRACK"}]}}}"#.utf8), observedAt: start.advanced(by: .seconds(1)))
        XCTAssertNil(tracker.resolve(changed))
        let back = try pausedAccountFrame(position: 1000, version: 3000, at: start.advanced(by: .seconds(2)))
        XCTAssertEqual(tracker.resolve(back)?.isPaused, true)
        XCTAssertEqual(tracker.confidence, .unknown)
    }

    func testJournalUsesAliasesAndBoundedHistory() throws {
        var journal = YnisonJournal()
        let state = try statusFixture(author: "private-author")
        journal.record(state, chosenID: "private-device", effective: state.anchor, confidence: .unknown)
        let exported = journal.export(version: "test", os: "test")
        XCTAssertFalse(exported.contains("private-author"))
        XCTAssertFalse(exported.contains("private-device"))
        XCTAssertFalse(exported.contains("Fixture"))
        XCTAssertTrue(exported.contains("rawPos="))
        for _ in 0..<1300 { journal.event("marker") }
        XCTAssertEqual(journal.count, 1200)
    }

    func testServerBackoffAndNumericCodes() throws {
        let data = Data(#"{"error":{"http_code":503,"grpc_code":14,"details":{},"extra_headers":{"ynison-error-code":"300100001","ynison-go-away-for-seconds":"12"}}}"#.utf8)
        XCTAssertThrowsError(try YnisonWire.state(from: data, observedAt: ContinuousClock().now)) {
            let error = $0 as? YnisonServerRejection
            XCTAssertEqual(error?.code, 300100001)
            XCTAssertEqual(error?.failure, .throttled(12))
        }
    }

    func testAccountTrackerDoesNotInventMotionForStaticFramesOrSeeks() throws {
        let start = ContinuousClock().now
        var tracker = YnisonWire.AccountPlaybackTracker()
        XCTAssertEqual(tracker.resolve(try pausedAccountFrame(position: 1000, version: 1, at: start))?.isPaused, true)
        XCTAssertEqual(tracker.resolve(try pausedAccountFrame(position: 1000, version: 1, at: start.advanced(by: .seconds(2))))?.isPaused, true)
        XCTAssertEqual(tracker.resolve(try pausedAccountFrame(position: 25000, version: 2, at: start.advanced(by: .seconds(3))))?.isPaused, true)
        XCTAssertEqual(tracker.resolve(try pausedAccountFrame(position: 26000, version: 3, at: start.advanced(by: .seconds(4)), track: "12"))?.isPaused, true)
        tracker.reset()
        XCTAssertEqual(tracker.resolve(try pausedAccountFrame(position: 27000, version: 4, at: start.advanced(by: .seconds(5)), track: "12"))?.isPaused, true)
    }

    private func pausedAccountFrame(position: Int, version: Int, at time: ContinuousClock.Instant,
                                    track: String = "11") throws -> YnisonWire.State {
        let data = Data("""
        {
          "devices":[],
          "player_state":{
            "status":{"duration_ms":90000,"progress_ms":\(position),"paused":true,
                      "version":{"timestamp_ms":\(version)}},
            "player_queue":{"playable_list":[{"playable_id":"\(track)","playable_type":"TRACK"}]}
          }
        }
        """.utf8)
        return try YnisonWire.state(from: data, observedAt: time)
    }

    func testRecentIOSQueueCanIdentifyMissingStatusAuthor() throws {
        let data = String(decoding: fixture(), as: UTF8.self)
            .replacingOccurrences(of: #""activeDeviceIdOptional":"head-unit","#, with: "")
            .replacingOccurrences(of: #""playerQueue":{"playableList""#,
                                  with: #""playerQueue":{"version":{"deviceId":"phone","timestampMs":"1700000001000"},"playableList""#)
        let state = try YnisonWire.state(from: Data(data.utf8), observedAt: ContinuousClock().now)
        let now = 1_700_000_005_000
        XCTAssertEqual(state.queueSource, "iOS")
        XCTAssertEqual(state.playbackPhoneID(preferred: nil, nowMS: now), "phone")
        XCTAssertEqual(state.phoneRejectionReason(preferred: nil, nowMS: now), "нет")
        let conflicting = data.replacingOccurrences(of: #""version":{"timestampMs":"1700000001000"}"#,
                                                      with: #""version":{"deviceId":"head-unit","timestampMs":"1700000001000"}"#)
        let other = try YnisonWire.state(from: Data(conflicting.utf8), observedAt: ContinuousClock().now)
        XCTAssertNil(other.playbackPhoneID(preferred: nil, nowMS: now))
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

    func testGoAwayDurationAndCodesArePreserved() throws {
        let json = #"{ "error":{"http_code":503,"grpc_code":14,"details":{"ynison-error-code":"500140000"},"extra_headers":{"ynison-go-away-for-seconds":"7200","ynison-backoff-millis":"0:1000:5000"}}}"#
        XCTAssertThrowsError(try YnisonWire.state(from: Data(json.utf8), observedAt: ContinuousClock().now)) {
            let rejection = $0 as? YnisonServerRejection
            XCTAssertEqual(rejection?.code, 500140000)
            XCTAssertEqual(rejection?.goAwaySeconds, 7200)
            XCTAssertEqual(rejection?.backoffMillis, [0, 1000, 5000])
            XCTAssertEqual(rejection?.failure, .throttled(60))
        }
        XCTAssertEqual(YnisonDiagnostic.handshake(.state, httpStatus: 503, retryAfter: "17").failure, .throttled(17))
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
