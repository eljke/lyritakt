import Foundation

public struct RecordingRequest: Equatable, Sendable {
    private let session, revision: UUID
    public let trackID: String
    private let consent: Bool

    public init(session: UUID, revision: UUID, trackID: String, consent: Bool) {
        self.session = session
        self.revision = revision
        self.trackID = trackID
        self.consent = consent
    }

    public func accepts(session: UUID, revision: UUID, trackID: String?, consent: Bool) -> Bool {
        self.session == session && self.revision == revision && self.trackID == trackID && self.consent == consent
    }
}

public enum LyricsSource: Equatable, Sendable {
    case local, yandex, lrclib, none

    public static func choose(local: Bool, original: Bool, consent: Bool) -> Self {
        if local { return .local }
        if original { return .yandex }
        return consent ? .lrclib : .none
    }
}

public enum LyricsFailure: Error, Equatable, Sendable {
    case denied, missing, limited, unavailable, disabled, malformed, expired

    public static func http(_ status: Int) -> Self {
        switch status {
        case 401, 403: return .denied
        case 404: return .missing
        case 429: return .limited
        default: return .unavailable
        }
    }
}

public enum RetryDelay {
    public static func seconds(_ value: String?, now: Date = Date()) -> Int {
        guard let value else { return 60 }
        if let n = Int(value), n >= 0 { return min(86400, max(1, n)) }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let target = format.date(from: value) else { return 60 }
        return min(86400, max(1, Int(target.timeIntervalSince(now).rounded(.up))))
    }
}

public struct OriginalLinkPolicy: Sendable {
    public let hosts: Set<String>
    public init(hosts: Set<String>) { self.hosts = hosts }

    public func validate(_ raw: String, expires: Date?, now: Date) throws -> URL {
        if let expires, expires <= now { throw LyricsFailure.expired }
        guard let url = URL(string: raw), url.scheme == "https",
              let host = url.host(), hosts.contains(host), url.port == nil,
              url.user == nil, url.password == nil, url.fragment == nil else { throw LyricsFailure.malformed }
        return url
    }

    public func check(_ data: Data, id: String, now: Date) throws -> URL {
        struct Envelope: Decodable {
            struct Result: Decodable {
                let downloadUrl: String?
                let trackId: String?
            }
            let result: Result
        }
        guard data.count <= 65536, let value = try? JSONDecoder().decode(Envelope.self, from: data),
              value.result.trackId == nil || value.result.trackId == id else { throw LyricsFailure.malformed }
        guard let link = value.result.downloadUrl, !link.isEmpty else { throw LyricsFailure.missing }
        return try validate(link, expires: nil, now: now)
    }

    public func lines(_ data: Data) throws -> [TimedLine] {
        guard data.count <= LRC.byteLimit, let text = String(data: data, encoding: .utf8) else { throw LyricsFailure.malformed }
        let lines = try LRC.parse(text)
        guard lines.contains(where: { !$0.text.isEmpty }) else { throw LyricsFailure.missing }
        return lines
    }
}

public struct YandexLyricsProvider: Sendable {
    public struct Access: Sendable {
        public let policy: OriginalLinkPolicy
        public let requestLRC: @Sendable (String) async throws -> Data
        public let downloadWithoutCredentials: @Sendable (URL) async throws -> Data
    }

    private let access: Access?
    public init(access: Access? = nil) { self.access = access }
    public var available: Bool { access != nil }

    public func lines(id: String) async throws -> [TimedLine] {
        guard let access else { throw LyricsFailure.disabled }
        guard !id.isEmpty, id.count <= 30, id.allSatisfy({ "0123456789".contains($0) }) else { throw LyricsFailure.malformed }
        try Task.checkCancellation()
        let body = try await access.requestLRC(id)
        try Task.checkCancellation()
        let url = try access.policy.check(body, id: id, now: Date())
        let data = try await access.downloadWithoutCredentials(url)
        try Task.checkCancellation()
        return try access.policy.lines(data)
    }
}
