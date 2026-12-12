import Foundation

public struct LyricsLibrary {
    public struct Entry {
        public let lines: [TimedLine]
        public let offsetMS: Int
    }

    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public func save(_ text: String, trackID: String, offsetMS: Int) throws {}

    public func load(trackID: String) throws -> Entry? { nil }

    public func removeAll() throws {}
}
