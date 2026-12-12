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

    public var request: URLRequest? { nil }
    public func lyrics(from data: Data) throws -> [TimedLine] { [] }
    public static func trackID(from link: String) -> String? { nil }
}
