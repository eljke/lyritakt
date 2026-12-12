import Foundation
import PlaybackCore

struct CatalogTrack {
    let recording: Recording
    let cover: URL?
}

@MainActor
final class TrackCatalog {
    enum Failure: LocalizedError {
        case missing, limited, unavailable, incomplete

        var errorDescription: String? {
            switch self {
            case .missing: return "Синхронный текст для этой версии не найден. Можно открыть свой LRC."
            case .limited: return "Слишком много запросов. Повторите позже."
            case .unavailable: return "Сервис недоступен. Проверьте сеть и повторите."
            case .incomplete: return "Не удалось определить запись. Укажите данные вручную."
            }
        }
    }

    private let session: URLSession
    private var nextLookup = Date.distantPast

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
        return CatalogTrack(recording: song, cover: cover)
    }

    func lines(for song: Recording) async throws -> [TimedLine] {
        guard let request = song.request else { throw Failure.incomplete }
        guard nextLookup <= Date() else { throw Failure.limited }
        nextLookup = Date().addingTimeInterval(1)
        let data = try await fetch(request, missing: .missing)
        try Task.checkCancellation()
        let lines = try song.lyrics(from: data)
        guard !lines.isEmpty else { throw Failure.missing }
        return lines
    }

    private func fetch(_ request: URLRequest, missing: Failure) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.unavailable }
        switch http.statusCode {
        case 200 where data.count <= 2_097_152: return data
        case 404: throw missing
        case 429:
            let seconds = Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60
            nextLookup = Date().addingTimeInterval(max(60, seconds))
            throw Failure.limited
        default: throw Failure.unavailable
        }
    }
}
