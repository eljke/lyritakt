import Foundation

public struct TimedLine: Equatable, Sendable {
    public let startMS: Int
    public let text: String
}

public enum LRC {
    public enum ParseError: Error {
        case tooLarge
    }

    public static let byteLimit = 512 * 1024
    public static let cueLimit = 20_000
    public static let expandedByteLimit = 2 * 1024 * 1024
    public static let lineByteLimit = 16 * 1024

    public static func parse(_ text: String) throws -> [TimedLine] {
        guard text.utf8.count <= byteLimit else { throw ParseError.tooLarge }
        let content = text.hasPrefix("\u{FEFF}") ? text.dropFirst() : text[...]
        var offset = 0
        var entries: [(time: Int, text: String)] = []
        var expandedBytes = 0
        for rawLine in content.split(whereSeparator: \.isNewline) {
            var line = rawLine[...]
            if line.hasPrefix("[offset:"), let end = line.firstIndex(of: "]"),
               let value = Int(line[line.index(line.startIndex, offsetBy: 8)..<end]) {
                offset = min(max(value, -600_000), 600_000)
                continue
            }
            var times: [Int] = []
            while line.first == "[", let end = line.firstIndex(of: "]"),
                  let time = milliseconds(line[line.index(after: line.startIndex)..<end]) {
                guard entries.count + times.count < cueLimit else { throw ParseError.tooLarge }
                times.append(time)
                line = line[line.index(after: end)...]
            }
            guard !times.isEmpty else { continue }
            let lyric = line.trimmingCharacters(in: .whitespaces)
            let bytes = lyric.utf8.count
            guard bytes <= lineByteLimit,
                  bytes * times.count <= expandedByteLimit - expandedBytes else {
                throw ParseError.tooLarge
            }
            expandedBytes += bytes * times.count
            entries.append(contentsOf: times.map { ($0, lyric) })
        }

        var groups: [Int: [String]] = [:]
        var seen: [Int: Set<String>] = [:]
        for (time, lyric) in entries {
            let start = max(0, time + offset)
            if seen[start, default: []].insert(lyric).inserted {
                groups[start, default: []].append(lyric)
            }
        }
        return try groups.keys.sorted().map { time in
            let lines = groups[time, default: []].filter { !$0.isEmpty }
            let bytes = lines.reduce(0) { $0 + $1.utf8.count } + max(0, lines.count - 1)
            guard bytes <= lineByteLimit else { throw ParseError.tooLarge }
            return TimedLine(startMS: time, text: lines.joined(separator: "\n"))
        }
    }

    private static func milliseconds(_ tag: Substring) -> Int? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let minutes = Int(parts[0]), (0...1440).contains(minutes) else { return nil }
        let seconds = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(seconds.count), let whole = Int(seconds[0]), (0...59).contains(whole) else {
            return nil
        }
        var fraction = 0
        if seconds.count == 2 {
            let digits = seconds[1]
            guard (1...3).contains(digits.count), digits.allSatisfy({ "0123456789".contains($0) }),
                  let value = Int(digits) else { return nil }
            fraction = value * [100, 10, 1][digits.count - 1]
        }
        return (minutes * 60 + whole) * 1000 + fraction
    }

    public static func currentIndex(in lines: [TimedLine], at positionMS: Int) -> Int? {
        var lower = 0
        var upper = lines.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if lines[middle].startMS <= positionMS {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return lower == 0 ? nil : lower - 1
    }
}
