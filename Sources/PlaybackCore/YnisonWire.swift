import Foundation
import CoreFoundation

public enum YnisonFailure: Error, Equatable, Sendable {
    case unauthorized, throttled(Int), invalidResponse, displaced, unavailable, idle
}

public enum YnisonWire {
    public static let redirectHost = "ynison.music.yandex.ru"
    public static let redirectPath = "/redirector.YnisonRedirectService/GetRedirectToYnison"
    public static let statePath = "/ynison_state.YnisonStateService/PutYnisonState"

    // WEB is the reference profile; mobile is a compatibility experiment
    // Both profiles still register a remote-only, inactive companion
    public enum ObserverProfile: Sendable {
        case mobile, web
        var type: String { self == .mobile ? "ANDROID" : "WEB" }
        var headerType: String { self == .mobile ? "2" : "1" }
        var appName: String { self == .mobile ? "ru.yandex.music" : "yandex-music" }
        var appVersion: String? { self == .mobile ? "2026.11.1" : nil }
    }

    public struct Redirect {
        public let host: String
        let ticket: String
        let session: String
        public let keepAliveSeconds: Int
        public let keepAliveTimeoutSeconds: Int
    }

    public struct Device: Equatable, Identifiable {
        public let id: String
        public let title: String
        public let isIOS: Bool
        public let isOnline: Bool
        public let canBePlayer: Bool?
    }

    public struct Track: Equatable {
        public let id: String
        public let title: String
    }

    public struct State {
        public let devices: [Device]
        public let activeID: String?
        public let track: Track?
        public fileprivate(set) var anchor: PlaybackAnchor?
        public let queueItemCount: Int
        public let hasStatus: Bool
        public let statusDeviceID: String?
        public let statusTimestampMS: Int?
        public let statusVersion: Int?
        public let rawProgressMS: Int?
        public let frameTimestampMS: Int?
        public let queueDeviceID: String?
        public let queueTimestampMS: Int?

        public var isServerDisconnect: Bool {
            statusDeviceID == "server-paused-on-active-device-disconnecting"
        }

        public var isStatusAuthoritative: Bool {
            guard let activeID, let statusDeviceID else { return false }
            return activeID == statusDeviceID && !isServerDisconnect
        }

        public var queueSource: String {
            guard let queueDeviceID else { return "нет" }
            guard let device = devices.first(where: { $0.id == queueDeviceID }) else { return "не в списке" }
            return device.isIOS ? "iOS" : "другое"
        }

        public var queueAgeMS: Int? {
            guard let frameTimestampMS, let queueTimestampMS,
                  queueTimestampMS > 0, frameTimestampMS >= queueTimestampMS else { return nil }
            return frameTimestampMS - queueTimestampMS
        }

        public var statusSource: String {
            if isServerDisconnect { return "server-disconnect" }
            guard let statusDeviceID else { return "missing" }
            guard let device = devices.first(where: { $0.id == statusDeviceID }) else { return "unknown" }
            return device.isIOS ? "iOS" : "other"
        }

        public var statusAgeMS: Int? {
            guard let frameTimestampMS, let statusTimestampMS,
                  statusTimestampMS > 0, frameTimestampMS >= statusTimestampMS else { return nil }
            return frameTimestampMS - statusTimestampMS
        }

        public func isObserverEcho(deviceID: String) -> Bool {
            activeID == deviceID || statusDeviceID == deviceID || queueDeviceID == deviceID
        }

        // The status author is weaker evidence than an explicit active device
        // Never use it to override a different active device or an explicit selection
        public func playbackPhoneID(preferred: String?, nowMS: Int) -> String? {
            if let activeID {
                guard preferred == nil || preferred == activeID,
                      devices.contains(where: { $0.id == activeID && $0.isIOS && $0.canBePlayer != false }) else { return nil }
                return activeID
            }
            guard !isServerDisconnect, track != nil, let anchor, let age = statusAgeMS,
                  let frame = frameTimestampMS, nowMS > 0, frame > 0,
                  abs(Double(nowMS) - Double(frame)) <= 120_000 else { return nil }
            let queueCandidate = queueAgeMS.map { $0 <= max(90_000, anchor.durationMS) } == true ? queueDeviceID : nil
            // A remote-only controller can author status updates without playing audio
            // Otherwise a conflicting author must not be relabelled as an iPhone
            let statusIsController = devices.contains { $0.id == statusDeviceID && $0.canBePlayer == false }
            let onlinePlayers = devices.filter { $0.isOnline && $0.canBePlayer != false }
            let solePhone = onlinePlayers.count == 1 && onlinePlayers.first?.isIOS == true
                ? onlinePlayers.first?.id : nil
            let source = (statusIsController ? nil : statusDeviceID) ?? queueCandidate ?? solePhone
            guard let source, preferred == nil || preferred == source,
                  devices.contains(where: { $0.id == source && $0.isIOS && $0.canBePlayer != false }) else { return nil }
            if anchor.isPaused {
                guard age <= 90_000 else { return nil }
            } else {
                guard age <= anchor.durationMS, anchor.positionMS < anchor.durationMS else { return nil }
            }
            return source
        }

        // Opt-in account-wide observation accepts a valid queue snapshot even
        // when Ynison has no active device, or reports a different device type
        public func playbackSourceID(preferred: String?, nowMS: Int, anyDevice: Bool = false) -> String? {
            guard anyDevice else {
                return confirmedPhoneID(preferred: preferred, nowMS: nowMS)
            }
            guard track != nil, let anchor, anchor.isValid else { return nil }
            return "ynison-account"
        }

        public func phoneRejectionReason(preferred: String?, nowMS: Int) -> String {
            if confirmedPhoneID(preferred: preferred, nowMS: nowMS) != nil { return "нет" }
            if let source = playbackPhoneID(preferred: preferred, nowMS: nowMS) {
                return devices.contains(where: { $0.id == source && $0.isOnline }) ? "нужна свежая позиция" : "iPhone офлайн"
            }
            if let activeID {
                if let preferred, preferred != activeID { return "выбрано другое устройство" }
                return "активное устройство не iOS или отсутствует в списке"
            }
            if let statusDeviceID {
                if let preferred, preferred != statusDeviceID { return "автор статуса не выбранный iPhone" }
                if !devices.contains(where: { $0.id == statusDeviceID && $0.isIOS }) { return "автор статуса не определён как iOS" }
            } else if queueAgeMS.map({ $0 <= 90_000 }) != true || queueSource != "iOS" {
                return "нет active ID и свежего автора iOS"
            }
            if track == nil || anchor == nil { return "нет трека или позиции" }
            guard let age = statusAgeMS, let frame = frameTimestampMS,
                  abs(Double(nowMS) - Double(frame)) <= 120_000 else { return "нет актуальной метки времени" }
            return "устаревший статус (\(age / 1000) с) или несовместимый источник"
        }

        public var activeDeviceKnown: Bool {
            guard let activeID else { return false }
            return devices.contains { $0.id == activeID }
        }

        public var queueSearchLink: String? {
            guard activeID?.isEmpty != false, let track else { return nil }
            let link = "https://music.yandex.ru/track/\(track.id)"
            return Recording.trackID(from: link) == track.id ? link : nil
        }

        public func confirmedPhoneID(preferred: String?, nowMS: Int) -> String? {
            guard !isServerDisconnect,
                  let id = playbackPhoneID(preferred: preferred, nowMS: nowMS),
                  devices.contains(where: { $0.id == id && $0.isOnline }) else { return nil }
            if activeID == nil {
                guard let age = statusAgeMS, age < 45_000, let anchor,
                      anchor.positionMS < anchor.durationMS else { return nil }
            }
            return id
        }

        public func phoneID(preferred: String?) -> String? {
            let phones = devices.filter { $0.isIOS && $0.isOnline && $0.canBePlayer != false }.map(\.id)
            if let preferred { return phones.contains(preferred) ? preferred : nil }
            if let activeID, phones.contains(activeID) { return activeID }
            return phones.count == 1 ? phones.first : nil
        }
    }

    // Each present protobuf block replaces the previous block; missing blocks are retained
    public struct StateAccumulator {
        private var snapshot: [String: Any] = [:]
        private var player: [String: Any] = [:]
        private var lastAnchor: PlaybackAnchor?
        public private(set) var frameKind = ""

        public init() {}

        public func receiveTimeout(at now: ContinuousClock.Instant) -> Duration {
            guard let lastAnchor, !lastAnchor.isPaused, lastAnchor.positionMS < lastAnchor.durationMS,
                  let active = snapshot["activeDeviceIdOptional"] as? String, !active.isEmpty else {
                return .seconds(120)
            }
            // Reserve five seconds for reconnect backoff and five for the new snapshot
            return max(.zero, now.duration(to: lastAnchor.observedAt.advanced(by: .seconds(35))))
        }

        public mutating func ingest(_ data: Data, observerID: String,
                                    observedAt: ContinuousClock.Instant, receivedAtMS: Int? = nil) throws -> State? {
            let frame = try YnisonWire.checkedObject(data)
            let incoming = frame.wire("playerState", "player_state") as? [String: Any]
            let active = frame.wire("activeDeviceIdOptional", "active_device_id_optional")
            let queue = incoming?.wire("playerQueue", "player_queue") as? [String: Any]
            let status = incoming?["status"] as? [String: Any]
            frameKind = "bytes=\(data.count) devices=\(frame["devices"] != nil) active=\(active != nil) queue=\(queue != nil) status=\(status != nil) pausedField=\(status?["paused"] != nil) ack=\(frame["rid"] != nil)"
            guard incoming != nil || frame["devices"] != nil || active != nil else {
                if frame["rid"] != nil { return nil }
                throw YnisonFailure.invalidResponse
            }
            if let devices = frame["devices"] { snapshot["devices"] = devices }
            if let active = active as? String, active != observerID {
                if let previous = snapshot["activeDeviceIdOptional"] as? String,
                   !previous.isEmpty, previous != active {
                    player.removeValue(forKey: "status")
                }
                snapshot["activeDeviceIdOptional"] = active
            }
            func author(_ block: [String: Any]) -> String? {
                (block["version"] as? [String: Any])?.wire("deviceId", "device_id") as? String
            }
            if let queue, author(queue) != observerID {
                func trackID(_ block: [String: Any]?) -> String? {
                    let list = block?.wire("playableList", "playable_list") as? [[String: Any]] ?? []
                    let index = YnisonWire.integer(block?.wire("currentPlayableIndex", "current_playable_index")) ?? 0
                    return list.indices.contains(index) ? list[index].wire("playableId", "playable_id") as? String : nil
                }
                if trackID(player["playerQueue"] as? [String: Any]) != trackID(queue) {
                    player.removeValue(forKey: "status")
                }
                player["playerQueue"] = queue
            }
            // Only a new player event can advance the freshness deadline
            let previousStatus = player["status"] as? NSDictionary
            var reuseAnchor = previousStatus != nil
            if let status, author(status) != observerID {
                reuseAnchor = previousStatus?.isEqual(to: status) == true
                if author(status) == "server-paused-on-active-device-disconnecting", active == nil {
                    snapshot["activeDeviceIdOptional"] = ""
                }
                player["status"] = status
            }
            snapshot["playerState"] = player
            snapshot["timestampMs"] = frame.wire("timestampMs", "timestamp_ms") ?? receivedAtMS
            let merged = try JSONSerialization.data(withJSONObject: snapshot)
            var state = try YnisonWire.state(from: merged, observedAt: observedAt, receivedAtMS: receivedAtMS)
            if reuseAnchor { state.anchor = lastAnchor }
            lastAnchor = state.anchor
            return state
        }
    }

    public enum PlaybackConfidence: String, Sendable {
        case reported, inferred, unknown
    }

    public struct AccountPlaybackTracker {
        private var previous: State?
        private var effective: PlaybackAnchor?
        public private(set) var confidence: PlaybackConfidence = .unknown

        public init() {}

        public mutating func reset() {
            previous = nil
            effective = nil
            confidence = .unknown
        }

        public mutating func resolve(_ state: State) -> PlaybackAnchor? {
            guard let track = state.track, let anchor = state.anchor, anchor.isValid else {
                reset()
                return nil
            }
            let prior = previous
            let old = effective
            if let prior, prior.track?.id == track.id, prior.statusDeviceID == state.statusDeviceID,
               let before = prior.statusTimestampMS, let after = state.statusTimestampMS,
               before > 0, after > 0, after < before {
                return old
            }
            defer { previous = state }
            func atPosition(_ position: Int, paused: Bool) -> PlaybackAnchor {
                PlaybackAnchor(positionMS: min(anchor.durationMS, max(0, position)),
                               durationMS: anchor.durationMS, isPaused: paused,
                               speed: anchor.speed, observedAt: anchor.observedAt)
            }
            let sameSource = prior?.statusDeviceID == state.statusDeviceID &&
                prior?.activeID == state.activeID && prior?.queueDeviceID == state.queueDeviceID
            let sameTrack = sameSource && prior?.track?.id == track.id && old?.durationMS == anchor.durationMS
            let sameEvent = sameTrack && prior?.statusTimestampMS == state.statusTimestampMS &&
                prior?.statusVersion == state.statusVersion && prior?.rawProgressMS == state.rawProgressMS &&
                prior?.anchor?.isPaused == anchor.isPaused
            if state.isServerDisconnect {
                confidence = .unknown
                effective = anchor
                return anchor
            }
            if state.isStatusAuthoritative || !anchor.isPaused {
                confidence = .reported
                effective = anchor
                return anchor
            }
            if sameEvent, let old {
                if confidence == .inferred && !old.isPaused {
                    let position = old.position(at: anchor.observedAt, freshness: .seconds(86_400))
                    effective = atPosition(position, paused: position >= anchor.durationMS)
                } else {
                    effective = atPosition(old.positionMS, paused: old.isPaused)
                }
                return effective
            }
            guard sameTrack, let prior, let old,
                  let oldProgress = prior.rawProgressMS, let progress = state.rawProgressMS else {
                confidence = .unknown
                effective = anchor
                return anchor
            }
            let elapsedMS: Double
            if let before = prior.statusTimestampMS, let after = state.statusTimestampMS,
               before > 0, after > before {
                elapsedMS = Double(after - before)
            } else if let before = prior.statusVersion, let after = state.statusVersion,
                      before != 0, after != 0, before != after, state.statusDeviceID != nil {
                let elapsed = prior.anchor?.observedAt.duration(to: anchor.observedAt).components
                elapsedMS = Double(elapsed?.seconds ?? 0) * 1000 + Double(elapsed?.attoseconds ?? 0) / 1e15
            } else {
                confidence = .unknown
                effective = anchor
                return anchor
            }
            guard elapsedMS >= 500, elapsedMS <= 600_000 else {
                confidence = .unknown
                effective = anchor
                return anchor
            }
            let advance = Double(progress - oldProgress)
            if abs(advance) <= 250, old.isPaused {
                confidence = .inferred
                effective = atPosition(progress, paused: false)
            } else if advance > 0, abs(advance - elapsedMS * old.speed) <= 1_500 {
                confidence = .inferred
                effective = atPosition(progress, paused: true)
            } else if confidence == .inferred {
                effective = atPosition(progress, paused: old.isPaused)
            } else {
                confidence = .unknown
                effective = anchor
            }
            return effective
        }
    }

    public static func redirect(from data: Data) throws -> Redirect {
        let object = try checkedObject(data)
        guard let host = object["host"] as? String, validHost(host),
              let ticket = object.wire("redirectTicket", "redirect_ticket") as? String, !ticket.isEmpty, ticket.utf8.count <= 4096,
              let session = integer(object.wire("sessionId", "session_id")), session != 0 else {
            throw YnisonFailure.invalidResponse
        }
        let keepAlive = object.wire("keepAliveParams", "keep_alive_params") as? [String: Any]
        let interval = integer(keepAlive?.wire("keepAliveTimeSeconds", "keep_alive_time_seconds")) ?? 20
        let timeout = integer(keepAlive?.wire("keepAliveTimeoutSeconds", "keep_alive_timeout_seconds")) ?? 20
        return Redirect(host: host.lowercased(), ticket: ticket, session: String(session),
                        keepAliveSeconds: (1...300).contains(interval) ? interval : 20,
                        keepAliveTimeoutSeconds: (1...120).contains(timeout) ? timeout : 20)
    }

    static func validHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        let suffixes = [".music.yandex.ru", ".music.yandex.net"]
        return lower.utf8.count <= 253 && suffixes.contains(where: lower.hasSuffix)
            && lower.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
                !label.isEmpty && label.count <= 63 && label.first != "-" && label.last != "-"
                    && label.allSatisfy { "abcdefghijklmnopqrstuvwxyz0123456789-".contains($0) }
            }
    }

    public static func validToken(_ token: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._~-")
        return (8...4096).contains(token.utf8.count) && token.unicodeScalars.allSatisfy(allowed.contains)
    }

    public static func socketRequest(token: String, deviceID: String, redirect: Redirect?,
                                     profile: ObserverProfile = .web) throws -> URLRequest {
        guard validToken(token) else { throw YnisonFailure.unauthorized }
        let host = redirect?.host ?? redirectHost
        let path = redirect == nil ? redirectPath : statePath
        guard let url = URL(string: "wss://\(host)\(path)") else { throw YnisonFailure.invalidResponse }
        let detail = try json(["app_name": profile.appName, "type": profile.headerType])
        var info = ["Ynison-Device-Id": deviceID, "Ynison-Device-Info": detail]
        if let redirect {
            info["Ynison-Redirect-Ticket"] = redirect.ticket
            info["Ynison-Session-Id"] = redirect.session
        }
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard let encoded = try json(info).addingPercentEncoding(withAllowedCharacters: unreserved) else {
            throw YnisonFailure.invalidResponse
        }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("Bearer, v2, \(encoded)", forHTTPHeaderField: "Sec-WebSocket-Protocol")
        request.setValue("https://music.yandex.ru", forHTTPHeaderField: "Origin")
        request.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    public static func registration(deviceID: String, profile: ObserverProfile = .web) throws -> String {
        var info = ["deviceId": deviceID, "type": profile.type, "title": "LyriTakt",
                    "appName": profile.appName]
        if let version = profile.appVersion { info["appVersion"] = version }
        return try json([
            "rid": UUID().uuidString.lowercased(),
            "playerActionTimestampMs": "0",
            "activityInterceptionType": "DO_NOT_INTERCEPT_BY_DEFAULT",
            "updateFullState": [
                "isCurrentlyActive": false,
                "playerState": [
                    "playerQueue": [
                        "currentPlayableIndex": -1, "options": ["repeatMode": "NONE"],
                        "version": ["deviceId": deviceID], "entityType": "VARIOUS", "fromOptional": ""
                    ],
                    "status": ["paused": true, "playbackSpeed": 1, "version": ["deviceId": deviceID]]
                ],
                "device": [
                    "capabilities": ["canBePlayer": false, "canBeRemoteController": true],
                    "volumeInfo": [String: Any](),
                    "info": info
                ]
            ]
        ])
    }

    public static func state(from data: Data, observedAt: ContinuousClock.Instant,
                             receivedAtMS: Int? = nil) throws -> State {
        let object = try checkedObject(data)
        guard object.keys.contains("devices") || object.wire("playerState", "player_state") != nil
                || object.wire("activeDeviceIdOptional", "active_device_id_optional") != nil else { throw YnisonFailure.invalidResponse }
        let deviceRows = object["devices"] as? [[String: Any]] ?? []
        var uniqueIDs = Set<String>()
        let devices: [Device] = deviceRows.compactMap { row in
            guard let info = row["info"] as? [String: Any], let id = info.wire("deviceId", "device_id") as? String,
                  !id.isEmpty, uniqueIDs.insert(id).inserted else { return nil }
            let isIOS = info["type"] as? String == "IOS" || integer(info["type"]) == 3
            let capabilities = row["capabilities"] as? [String: Any]
            let canPlay = capabilities?.wire("canBePlayer", "can_be_player") as? Bool
            return Device(id: id, title: info["title"] as? String ?? "", isIOS: isIOS,
                          isOnline: row.wire("isOffline", "is_offline") as? Bool != true,
                          canBePlayer: canPlay)
        }
        let reportedActiveID = object.wire("activeDeviceIdOptional", "active_device_id_optional") as? String
        let activeID = reportedActiveID.flatMap { $0.isEmpty ? nil : $0 }
        let player = object.wire("playerState", "player_state") as? [String: Any]
        let queue = player?.wire("playerQueue", "player_queue") as? [String: Any]
        let list = queue?.wire("playableList", "playable_list") as? [[String: Any]] ?? []
        // A missing proto3 scalar index defaults to the first item of a nonempty queue
        let reportedIndex = queue?.wire("currentPlayableIndex", "current_playable_index")
        let index = integer(reportedIndex) ?? (reportedIndex == nil ? 0 : -1)
        let track = list.indices.contains(index) ? parseTrack(list[index]) : nil
        let status = player?["status"] as? [String: Any]
        let version = status?["version"] as? [String: Any]
        let reportedFrameMS = integer(object.wire("timestampMs", "timestamp_ms"))
        let frameMS = reportedFrameMS.flatMap { $0 > 0 ? $0 : nil } ?? receivedAtMS
        let sourceID = (version?.wire("deviceId", "device_id") as? String).flatMap { $0.isEmpty ? nil : $0 }
        let statusMS = integer(version?.wire("timestampMs", "timestamp_ms"))
        let statusVersion = integer(version?["version"])
        // Only a matching active player can establish an omitted protobuf zero
        let progress = status?.wire("progressMs", "progress_ms")
        let rawProgress = progress == nil && activeID != nil && activeID == sourceID ? 0 : integer(progress)
        let queueVersion = queue?["version"] as? [String: Any]
        let queueID = (queueVersion?.wire("deviceId", "device_id") as? String).flatMap { $0.isEmpty ? nil : $0 }
        let queueMS = integer(queueVersion?.wire("timestampMs", "timestamp_ms"))
        let anchor = player.flatMap { parseAnchor($0, progress: rawProgress, frameMS: frameMS, observedAt: observedAt) }
        return State(devices: devices, activeID: activeID, track: track, anchor: anchor,
                     queueItemCount: list.count, hasStatus: status != nil,
                     statusDeviceID: sourceID, statusTimestampMS: statusMS, statusVersion: statusVersion,
                     rawProgressMS: rawProgress, frameTimestampMS: frameMS,
                     queueDeviceID: queueID, queueTimestampMS: queueMS)
    }

    private static func parseTrack(_ item: [String: Any]) -> Track? {
        let type = item.wire("playableType", "playable_type")
        guard type as? String == "TRACK" || integer(type) == 1,
              let id = item.wire("playableId", "playable_id") as? String, !id.isEmpty else { return nil }
        return Track(id: id, title: item["title"] as? String ?? "")
    }

    private static func parseAnchor(_ player: [String: Any], progress: Int?, frameMS: Int?, observedAt: ContinuousClock.Instant) -> PlaybackAnchor? {
        guard let status = player["status"] as? [String: Any],
              let duration = integer(status.wire("durationMs", "duration_ms")), (1...86_400_000).contains(duration) else { return nil }
        guard let progress, (0...duration).contains(progress) else { return nil }
        let isPaused: Bool
        if let value = status["paused"] {
            guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
            isPaused = number.boolValue
        } else {
            isPaused = false
        }
        let speed: Double
        if let value = status.wire("playbackSpeed", "playback_speed") {
            guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
            let reportedSpeed = number.doubleValue
            guard reportedSpeed == 0 || (0.25...4).contains(reportedSpeed) else { return nil }
            speed = reportedSpeed == 0 ? 1 : reportedSpeed
        } else {
            speed = 1
        }
        let version = status["version"] as? [String: Any]
        let updateMS = integer(version?.wire("timestampMs", "timestamp_ms"))
        // Use server time for initial correction and a monotonic clock after receipt
        var position = progress
        if !isPaused, let frameMS, let updateMS, updateMS > 0, frameMS >= updateMS {
            let elapsed = min(frameMS - updateMS, duration)
            position = min(duration, progress + Int(Double(elapsed) * speed))
        }
        return PlaybackAnchor(positionMS: position, durationMS: duration, isPaused: isPaused, speed: speed, observedAt: observedAt)
    }

    private static func checkedObject(_ data: Data) throws -> [String: Any] {
        guard data.count <= 2 * 1024 * 1024,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw YnisonFailure.invalidResponse
        }
        if let error = object["error"] as? [String: Any] {
            let http = integer(error.wire("http_code", "httpCode"))
            let grpc = integer(error.wire("grpc_code", "grpcCode"))
            if http == 401 || http == 403 || grpc == 7 || grpc == 16 { throw YnisonFailure.unauthorized }
            let primary = error["details"] as? [String: Any] ?? [:]
            let extra = error.wire("extra_headers", "extraHeaders") as? [String: Any] ?? [:]
            let details = extra.merging(primary) { _, value in value }
            let code = integer(details["ynison-error-code"])
            if code == 400090001 { throw YnisonFailure.displaced }
            let goAway = max(0, integer(details["ynison-go-away-for-seconds"]) ?? 0)
            let ladder = (details["ynison-backoff-millis"] as? String)?
                .split(separator: ":").compactMap { Int($0) }.filter { $0 >= 0 }.sorted() ?? []
            let delay = YnisonRetryWindow.serverDelay(goAway: goAway, ladder: ladder,
                                                      isLimited: http == 429 || grpc == 8, code: code)
            if http == 429 || grpc == 8, code == nil, goAway == 0, ladder.isEmpty {
                throw YnisonFailure.throttled(delay ?? 60)
            }
            throw YnisonServerRejection(http: http, grpc: grpc, code: code, goAwaySeconds: goAway,
                                        backoffMillis: ladder,
                                        failure: delay.map { .throttled($0) } ?? .unavailable)
        }
        return object
    }

    private static func json(_ object: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private static func integer(_ value: Any?) -> Int? {
        if let string = value as? String { return Int(string) }
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return value as? Int
    }
}

private extension Dictionary where Key == String, Value == Any {
    func wire(_ key: String, _ alias: String) -> Any? {
        self[key] ?? self[alias]
    }
}
