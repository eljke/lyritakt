import Foundation
import PlaybackCore

struct CatalogTrack {
    let recording: Recording
    let cover: URL?
    var palette: ArtworkPalette? = nil
}

@MainActor
final class TrackCatalog {
    enum Failure: LocalizedError {
        case missing, limited, unavailable, incomplete, denied, malformed

        var errorDescription: String? {
            switch self {
            case .denied: return "Сервис отказал в доступе. Выберите свой текст."
            case .malformed: return "Не удалось прочитать ответ. Попробуйте позже."
            case .missing: return "Синхронный текст не найден в LRCLIB. Можно загрузить свой."
            case .limited: return "Слишком много запросов. Повторите позже."
            case .unavailable: return "Сервис недоступен. Проверьте сеть и повторите."
            case .incomplete: return "Песня не найдена. Проверьте название и исполнителя."
            }
        }
    }

    private let session: URLSession
    private let clock = ContinuousClock()
    private var nextLookup: ContinuousClock.Instant?

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 18
        session = URLSession(configuration: config, delegate: RejectRedirects(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func track(id: String) async throws -> CatalogTrack {
        guard (1...30).contains(id.count), id.allSatisfy({ "0123456789".contains($0) }),
              let url = URL(string: "https://api.music.yandex.net/tracks/\(id)") else { throw Failure.incomplete }
        let data = try await fetch(URLRequest(url: url, timeoutInterval: 12), missing: .incomplete)
        struct Response: Decodable {
            struct Track: Decodable {
                struct Artist: Decodable { let name: String }
                struct Album: Decodable { let title: String }
                let id: String
                let title: String
                let version: String?
                let durationMs: Int
                let coverUri: String?
                struct Colors: Decodable {
                    let average: String?
                    let accent: String?

                    init(from decoder: Decoder) throws {
                        let values = try? decoder.singleValueContainer().decode([String: String].self)
                        average = values?["average"]
                        accent = values?["accent"]
                    }
                }
                let derivedColors: Colors?
                let artists: [Artist]
                let albums: [Album]
            }
            let result: [Track]
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard let item = response.result.first(where: { $0.id == id }),
              (1000...86_400_000).contains(item.durationMs) else { throw Failure.incomplete }
        let version = item.version?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let song = Recording(title: version.isEmpty ? item.title : "\(item.title) (\(version))",
                             artist: item.artists.map(\.name).joined(separator: ", "),
                             album: item.albums.first?.title ?? "", durationMS: item.durationMs)
        var cover: URL?
        if let path = item.coverUri, path.hasPrefix("avatars.yandex.net/get-music-content/"),
           let image = URL(string: "https://" + path.replacingOccurrences(of: "%%", with: "200x200")),
           image.host() == "avatars.yandex.net" {
            cover = image
        }
        let colors = item.derivedColors
        return CatalogTrack(recording: song, cover: cover,
                            palette: ArtworkPalette(average: colors?.average, accent: colors?.accent))
    }

    func lines(for song: Recording) async throws -> [TimedLine] {
        guard let request = song.request else { throw Failure.incomplete }
        try await waitForLookup()
        do {
            let data = try await fetch(request, missing: .missing)
            try Task.checkCancellation()
            let lines = try song.lyrics(from: data)
            if !lines.isEmpty { return lines }
        } catch Failure.missing {
            // Search other releases of the same recording.
        } catch is DecodingError {
            throw Failure.malformed
        }
        guard let fallback = song.searchRequest else { throw Failure.missing }
        try await waitForLookup()
        let data = try await fetch(fallback, missing: .missing)
        try Task.checkCancellation()
        let lines: [TimedLine]
        do { lines = try song.searchLyrics(from: data) }
        catch { throw Failure.malformed }
        guard !lines.isEmpty else { throw Failure.missing }
        return lines
    }

    private func waitForLookup() async throws {
        if let nextLookup, clock.now < nextLookup {
            guard clock.now.duration(to: nextLookup) <= .seconds(1) else { throw Failure.limited }
            try await clock.sleep(until: nextLookup)
        }
        try Task.checkCancellation()
        nextLookup = clock.now.advanced(by: .seconds(1))
    }

    func coverData(_ url: URL) async throws -> Data {
        guard url.scheme == "https", url.host() == "avatars.yandex.net", url.user == nil,
              url.password == nil, url.port == nil, url.path.hasPrefix("/get-music-content/") else { throw Failure.incomplete }
        return try await fetch(URLRequest(url: url, timeoutInterval: 8), missing: .missing)
    }

    private func fetch(_ request: URLRequest, missing: Failure) async throws -> Data {
        let (bytes, response) = try await session.bytes(for: request)
        defer { bytes.task.cancel() }
        guard let http = response as? HTTPURLResponse else { throw Failure.unavailable }
        switch http.statusCode {
        case 200:
            return try await Self.collect(bytes, expected: response.expectedContentLength)
        case 401, 403: throw Failure.denied
        case 404: throw missing
        case 429:
            let seconds = RetryDelay.seconds(http.value(forHTTPHeaderField: "Retry-After"))
            nextLookup = clock.now.advanced(by: .seconds(seconds))
            throw Failure.limited
        default: throw Failure.unavailable
        }
    }

    private nonisolated static func collect(_ bytes: URLSession.AsyncBytes, expected: Int64) async throws -> Data {
        let limit = 2_097_152
        guard expected <= Int64(limit) else { throw Failure.unavailable }
        var data = Data()
        data.reserveCapacity(expected > 0 ? Int(expected) : 4096)
        for try await byte in bytes {
            guard data.count < limit else { throw Failure.unavailable }
            data.append(byte)
            if data.count.isMultiple(of: 4096) { try Task.checkCancellation() }
        }
        try Task.checkCancellation()
        return data
    }
}
