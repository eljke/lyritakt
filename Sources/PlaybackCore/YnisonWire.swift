import Foundation
import CoreFoundation

public enum YnisonFailure: Error, Equatable {
    case unauthorized, throttled(Int), invalidResponse, displaced, unavailable, idle
}

public enum YnisonWire {
    public static let redirectHost = "ynison.music.yandex.ru"
    public static let redirectPath = "/redirector.YnisonRedirectService/GetRedirectToYnison"
    public static let statePath = "/ynison_state.YnisonStateService/PutYnisonState"

    public struct Redirect {
        public let host: String
        let ticket: String
        let session: String
    }

    public struct Device: Equatable, Identifiable {
        public let id: String
        public let title: String
        public let isIOS: Bool
        public let isOnline: Bool
    }

    public struct Track: Equatable {
        public let id: String
        public let title: String
    }

    public struct State {
        public let devices: [Device]
        public let activeID: String?
        public let track: Track?
        public let anchor: PlaybackAnchor?

        public func phoneID(preferred: String?) -> String? {
            let phones = devices.filter { $0.isIOS && $0.isOnline }.map(\.id)
            if let preferred { return phones.contains(preferred) ? preferred : nil }
            return phones.count == 1 ? phones.first : nil
        }
    }

    public static func redirect(from data: Data) throws -> Redirect {
        let object = try checkedObject(data)
        guard let host = object["host"] as? String, validHost(host),
              let ticket = object["redirectTicket"] as? String, !ticket.isEmpty, ticket.utf8.count <= 4096,
              let session = integer(object["sessionId"]), session != 0 else {
            throw YnisonFailure.invalidResponse
        }
        return Redirect(host: host.lowercased(), ticket: ticket, session: String(session))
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

    public static func socketRequest(token: String, deviceID: String, redirect: Redirect?) throws -> URLRequest {
        guard validToken(token) else { throw YnisonFailure.unauthorized }
        let host = redirect?.host ?? redirectHost
        let path = redirect == nil ? redirectPath : statePath
        guard let url = URL(string: "wss://\(host)\(path)") else { throw YnisonFailure.invalidResponse }
        let name = "Lyrics Companion"
        let detail = try json(["app_name": name, "type": "1"])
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

    public static func registration(deviceID: String) throws -> String {
        try json([
            "rid": UUID().uuidString.lowercased(),
            "playerActionTimestampMs": "0",
            "activityInterceptionType": "DO_NOT_INTERCEPT_BY_DEFAULT",
            "updateFullState": [
                "isCurrentlyActive": false,
                "playerState": [
                    "playerQueue": [
                        "currentPlayableIndex": -1, "options": ["repeatMode": "NONE"],
                        "version": ["deviceId": deviceID], "entityType": "VARIOUS"
                    ],
                    "status": ["paused": true, "playbackSpeed": 1, "version": ["deviceId": deviceID]]
                ],
                "device": [
                    "capabilities": ["canBePlayer": false, "canBeRemoteController": true],
                    "info": ["deviceId": deviceID, "type": "WEB", "title": "Lyrics Companion", "appName": "Lyrics Companion"]
                ]
            ]
        ])
    }

    public static func state(from data: Data, observedAt: ContinuousClock.Instant) throws -> State {
        let object = try checkedObject(data)
        guard object.keys.contains("devices") || object.keys.contains("playerState")
                || object.keys.contains("activeDeviceIdOptional") else { throw YnisonFailure.invalidResponse }
        let deviceRows = object["devices"] as? [[String: Any]] ?? []
        var uniqueIDs = Set<String>()
        let devices: [Device] = deviceRows.compactMap { row in
            guard let info = row["info"] as? [String: Any], let id = info["deviceId"] as? String,
                  !id.isEmpty, uniqueIDs.insert(id).inserted else { return nil }
            let isIOS = info["type"] as? String == "IOS" || integer(info["type"]) == 3
            return Device(id: id, title: info["title"] as? String ?? "", isIOS: isIOS, isOnline: row["isOffline"] as? Bool != true)
        }
        let activeID = object["activeDeviceIdOptional"] as? String
        let player = object["playerState"] as? [String: Any]
        let queue = player?["playerQueue"] as? [String: Any]
        let list = queue?["playableList"] as? [[String: Any]] ?? []
        // A missing proto3 scalar index defaults to the first item of a nonempty queue
        let index = integer(queue?["currentPlayableIndex"]) ?? (queue?["currentPlayableIndex"] == nil ? 0 : -1)
        let track = list.indices.contains(index) ? parseTrack(list[index]) : nil
        let anchor = player.flatMap { parseAnchor($0, frameMS: integer(object["timestampMs"]), observedAt: observedAt) }
        return State(devices: devices, activeID: activeID, track: track, anchor: anchor)
    }

    private static func parseTrack(_ item: [String: Any]) -> Track? {
        guard item["playableType"] as? String == "TRACK" || integer(item["playableType"]) == 1,
              let id = item["playableId"] as? String, !id.isEmpty else { return nil }
        return Track(id: id, title: item["title"] as? String ?? "")
    }

    private static func parseAnchor(_ player: [String: Any], frameMS: Int?, observedAt: ContinuousClock.Instant) -> PlaybackAnchor? {
        guard let status = player["status"] as? [String: Any],
              let duration = integer(status["durationMs"]), (1...86_400_000).contains(duration) else { return nil }
        guard let progress = integer(status["progressMs"]), (0...duration).contains(progress) else { return nil }
        let isPaused: Bool
        if let value = status["paused"] {
            guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
            isPaused = number.boolValue
        } else {
            isPaused = false
        }
        let speed: Double
        if let value = status["playbackSpeed"] {
            guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  (0.25...4).contains(number.doubleValue) else { return nil }
            speed = number.doubleValue
        } else {
            speed = 1
        }
        let version = status["version"] as? [String: Any]
        let updateMS = integer(version?["timestampMs"])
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
            let http = integer(error["http_code"])
            let grpc = integer(error["grpc_code"])
            if http == 401 || http == 403 || grpc == 7 || grpc == 16 { throw YnisonFailure.unauthorized }
            if http == 429 || grpc == 8 { throw YnisonFailure.throttled(60) }
            let details = (error["details"] ?? error["extra_headers"]) as? [String: Any]
            if details?["ynison-error-code"] as? String == "400090001" { throw YnisonFailure.displaced }
            throw YnisonFailure.unavailable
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
