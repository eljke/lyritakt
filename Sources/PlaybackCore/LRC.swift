import Foundation

public struct TimedLine: Equatable, Sendable {
    public let startMS: Int
    public let text: String
}

public enum LRC {
    public static func parse(_ text: String) throws -> [TimedLine] {
        []
    }
}
