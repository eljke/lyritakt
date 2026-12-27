import Foundation

public struct Recording: Equatable, Sendable {
    public let title: String
    public let artist: String
    public let album: String
    public let durationMS: Int

    public init(title: String, artist: String, album: String, durationMS: Int) {
        self.title = title
        self.artist = artist
        self.album = album
        self.durationMS = durationMS
    }

    public var request: URLRequest? {
        let fields = ["track_name": title, "artist_name": artist, "album_name": album]
        guard fields.values.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf8.count <= 512 }),
              (1000...86_400_000).contains(durationMS) else { return nil }
        var url = URLComponents()
        url.scheme = "https"
        url.host = "lrclib.net"
        url.path = "/api/get"
        url.queryItems = fields.sorted(by: { $0.key < $1.key }).map { URLQueryItem(name: $0.key, value: $0.value) }
            + [URLQueryItem(name: "duration", value: String((durationMS + 500) / 1000))]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let endpoint = url.url else { return nil }
        var request = URLRequest(url: endpoint, timeoutInterval: 12)
        request.setValue("LyriTakt/0.9.0 (https://github.com/eljke/lyritakt)", forHTTPHeaderField: "User-Agent")
        return request
    }

    public var searchRequest: URLRequest? {
        guard let request, let endpoint = request.url,
              var url = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else { return nil }
        url.path = "/api/search"
        url.queryItems = [URLQueryItem(name: "track_name", value: title),
                          URLQueryItem(name: "artist_name", value: artist)]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let endpoint = url.url else { return nil }
        var result = request
        result.url = endpoint
        return result
    }

    private struct Result: Decodable {
        let trackName: String
        let artistName: String
        let albumName: String
        let duration: Double
        let instrumental: Bool
        let syncedLyrics: String?
    }

    private func normalized(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
    }

    private func matchingLines(_ result: Result, requireAlbum: Bool, tolerance: Double) throws -> [TimedLine] {
        guard !result.instrumental, let text = result.syncedLyrics,
              normalized(result.trackName) == normalized(title),
              normalized(result.artistName) == normalized(artist),
              !requireAlbum || normalized(result.albumName) == normalized(album),
              result.duration.isFinite,
              abs(result.duration * 1000 - Double(durationMS)) <= tolerance else { return [] }
        let lines = try LRC.parse(text)
        guard lines.contains(where: { !$0.text.isEmpty }),
              let last = lines.last, Double(last.startMS) <= Double(durationMS) + tolerance else { return [] }
        return lines
    }

    public func lyrics(from data: Data) throws -> [TimedLine] {
        let result = try JSONDecoder().decode(Result.self, from: data)
        return try matchingLines(result, requireAlbum: true, tolerance: 2000)
    }

    public func searchLyrics(from data: Data) throws -> [TimedLine] {
        let results = try JSONDecoder().decode([Result].self, from: data)
        let candidates = results.prefix(100).compactMap { result -> (lines: [TimedLine], sameAlbum: Bool, delta: Double)? in
            guard let lines = try? matchingLines(result, requireAlbum: false, tolerance: 3000),
                  !lines.isEmpty else { return nil }
            return (lines, normalized(result.albumName) == normalized(album),
                    abs(result.duration * 1000 - Double(durationMS)))
        }.sorted { a, b in
            if a.sameAlbum != b.sameAlbum { return a.sameAlbum }
            return a.delta < b.delta
        }
        guard let best = candidates.first else { return [] }
        // Equally plausible, different timed texts require user selection
        guard !candidates.dropFirst().contains(where: {
            $0.sameAlbum == best.sameAlbum && abs($0.delta - best.delta) < 500 && $0.lines != best.lines
        }) else { return [] }
        return best.lines
    }

    public static func sharedTrackLink(_ input: String) -> String? {
        guard input.utf8.count <= 16_384 else { return nil }
        let ids = Set(input.split(whereSeparator: \.isWhitespace).compactMap { trackID(from: String($0)) })
        guard ids.count == 1, let id = ids.first else { return nil }
        return "https://music.yandex.ru/track/\(id)"
    }

    public static func trackID(from link: String) -> String? {
        guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https", url.host() == "music.yandex.ru",
              url.user == nil, url.password == nil, url.port == nil else { return nil }
        let parts = url.path.split(separator: "/")
        func numeric(_ id: Substring) -> Bool {
            (1...30).contains(id.count) && id.allSatisfy { "0123456789".contains($0) }
        }
        guard parts.count == 2 || (parts.count == 4 && parts[0] == "album" && numeric(parts[1])),
              parts[parts.count - 2] == "track", let id = parts.last, numeric(id) else { return nil }
        return String(id)
    }
}
