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

    public func lyrics(from data: Data) throws -> [TimedLine] {
        struct Result: Decodable {
            let trackName: String
            let artistName: String
            let albumName: String
            let duration: Double
            let instrumental: Bool
            let syncedLyrics: String?
        }
        let result = try JSONDecoder().decode(Result.self, from: data)
        func normalized(_ value: String) -> String {
            value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
        }
        guard !result.instrumental, let text = result.syncedLyrics,
              normalized(result.trackName) == normalized(title),
              normalized(result.artistName) == normalized(artist),
              normalized(result.albumName) == normalized(album),
              abs(result.duration * 1000 - Double(durationMS)) <= 2000 else { return [] }
        let lines = try LRC.parse(text)
        guard lines.contains(where: { !$0.text.isEmpty }),
              let last = lines.last, last.startMS <= durationMS + 2000 else { return [] }
        return lines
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
