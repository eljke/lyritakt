import Foundation

/// A snapshot of line-level LRC timing. Progress is an interval estimate,
/// not word-level timing or evidence of what a physical display rendered.
public struct KaraokeFrame: Equatable, Sendable {
    public enum Phase: String, Sendable {
        case disconnected, noLyrics, beforeFirstLine, instrumental, singing, finished
    }

    public let phase: Phase
    public let positionMS: Int
    public let durationMS: Int
    public let paused: Bool
    public let index: Int?
    public let previous: String?
    public let current: String?
    public let next: String?
    public let cueStartMS: Int?
    public let adjustedPositionMS: Int
    public let cueProgress: Double

    public static func make(
        lines: [TimedLine], anchor: PlaybackAnchor?, offsetMS: Int,
        at now: ContinuousClock.Instant, freshness: Duration = .seconds(45)
    ) -> Self {
        func empty(_ phase: Phase, position: Int = 0, duration: Int = 0,
                   paused: Bool = false) -> Self {
            .init(phase: phase, positionMS: position, durationMS: duration, paused: paused,
                  index: nil, previous: nil, current: nil, next: nil, cueStartMS: nil,
                  adjustedPositionMS: position, cueProgress: 0)
        }

        guard let anchor, anchor.durationMS > 0, anchor.durationMS <= 604_800_000,
              anchor.speed.isFinite, anchor.speed >= 0, anchor.speed <= 16,
              anchor.observedAt <= now, anchor.observedAt.duration(to: now) < freshness
        else { return empty(.disconnected) }

        let position = anchor.position(at: now, freshness: freshness)
        let duration = anchor.durationMS
        if position >= duration {
            return empty(.finished, position: position, duration: duration, paused: anchor.isPaused)
        }
        let offset = max(-5000, min(5000, offsetMS))
        let adjusted = position + offset
        guard let window = LRC.window(in: lines, at: adjusted) else {
            return empty(.noLyrics, position: position, duration: duration, paused: anchor.isPaused)
        }
        guard let index = window.index else {
            return .init(phase: .beforeFirstLine, positionMS: position, durationMS: duration,
                         paused: anchor.isPaused, index: nil, previous: nil, current: nil,
                         next: window.next, cueStartMS: nil, adjustedPositionMS: adjusted,
                         cueProgress: 0)
        }

        let start = lines[index].startMS
        let end = min(index + 1 < lines.count ? lines[index + 1].startMS : duration + offset,
                      duration + offset)
        let progress = end > start ? min(1, max(0, Double(adjusted - start) / Double(end - start))) : 0
        return .init(phase: window.current?.isEmpty == true ? .instrumental : .singing,
                     positionMS: position, durationMS: duration, paused: anchor.isPaused,
                     index: index, previous: window.previous, current: window.current, next: window.next,
                     cueStartMS: start, adjustedPositionMS: adjusted, cueProgress: progress)
    }
}
