import Foundation

public struct VideoTimeline: Sendable {
    public struct Target: Sendable {
        public let positionMS: Int
        public let rate: Float
        public let window: LyricWindow
    }

    private let lines: [TimedLine]
    private let offsetMS: Int
    public let durationMS: Int
    public let times: [Int]

    public init?(lines: [TimedLine], durationMS: Int, offsetMS: Int) {
        guard (1000...900_000).contains(durationMS), (-5000...5000).contains(offsetMS),
              (1...600).contains(lines.count),
              let first = lines.first, first.startMS - offsetMS < durationMS else { return nil }
        self.lines = lines
        self.durationMS = durationMS
        self.offsetMS = offsetMS
        times = [0] + lines.map { $0.startMS - offsetMS }.filter { $0 > 0 && $0 < durationMS }
    }

    public var sampleTimes: [Int] {
        var samples = times
        if let last = samples.last, last < durationMS - 1 {
            samples.append(last + (durationMS - last) / 2)
        }
        return samples
    }

    public func window(at ms: Int) -> LyricWindow? {
        guard (0..<durationMS).contains(ms) else { return nil }
        return LRC.window(in: lines, at: ms + offsetMS)
    }

    public func waitingForNextTrack(anchor: PlaybackAnchor?, at now: ContinuousClock.Instant) -> Bool {
        guard let anchor, anchor.durationMS == durationMS, !anchor.isStale(at: now) else { return false }
        return anchor.position(at: now) == durationMS
    }

    public func target(anchor: PlaybackAnchor?, at now: ContinuousClock.Instant, freshness: Duration) -> Target? {
        guard let anchor, anchor.isValid, anchor.durationMS == durationMS,
              anchor.observedAt <= now, anchor.observedAt.duration(to: now) < freshness else { return nil }
        let position = anchor.position(at: now, freshness: freshness)
        guard let window = window(at: position) else { return nil }
        return Target(positionMS: position, rate: anchor.isPaused ? 0 : Float(anchor.speed), window: window)
    }
}
