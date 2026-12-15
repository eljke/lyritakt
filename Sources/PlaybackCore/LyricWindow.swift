import Foundation

public struct LyricWindow: Equatable, Sendable {
    public let index: Int?
    public let previous: String?
    public let current: String?
    public let next: String?
}

public extension LRC {
    static func window(in lines: [TimedLine], at positionMS: Int) -> LyricWindow? {
        guard !lines.isEmpty else { return nil }
        guard let index = currentIndex(in: lines, at: positionMS) else {
            return LyricWindow(index: nil, previous: nil, current: nil, next: lines.first?.text)
        }
        return LyricWindow(index: index,
                           previous: index > 0 ? lines[index - 1].text : nil,
                           current: lines[index].text,
                           next: index + 1 < lines.count ? lines[index + 1].text : nil)
    }
}
