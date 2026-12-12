import Foundation

public struct LyricsLibrary {
    public struct Entry {
        public let lines: [TimedLine]
        public let offsetMS: Int
        public let text: String
    }

    private struct Record: Codable {
        let text: String
        let offsetMS: Int
    }

    private let directory: URL
    private static let recordLimit = LRC.byteLimit * 6 + 1024

    public init(directory: URL) {
        self.directory = directory
    }

    private func file(_ id: String) throws -> URL {
        guard (1...40).contains(id.utf8.count), id.allSatisfy({ "0123456789".contains($0) }) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        return directory.appendingPathComponent(id + ".json")
    }

    public func save(_ text: String, trackID: String, offsetMS: Int) throws {
        let url = try file(trackID)
        guard try LRC.parse(text).contains(where: { !$0.text.isEmpty }), abs(Double(offsetMS)) <= 5000 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try folder.setResourceValues(attributes)
        let data = try JSONEncoder().encode(Record(text: text, offsetMS: offsetMS))
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }

    public func load(trackID: String) throws -> Entry? {
        let url = try file(trackID)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: Self.recordLimit + 1) ?? Data()
        guard data.count <= Self.recordLimit else { throw CocoaError(.fileReadCorruptFile) }
        let record = try JSONDecoder().decode(Record.self, from: data)
        let lines = try LRC.parse(record.text)
        guard (-5000...5000).contains(record.offsetMS), lines.contains(where: { !$0.text.isEmpty }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return Entry(lines: lines, offsetMS: record.offsetMS, text: record.text)
    }

    public func removeAll() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }
}
