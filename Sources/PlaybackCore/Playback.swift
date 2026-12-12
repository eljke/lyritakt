import Foundation

public struct PlaybackAnchor: Equatable, Sendable {
    public let positionMS: Int
    public let durationMS: Int
    public let isPaused: Bool
    public let speed: Double
    public let observedAt: ContinuousClock.Instant

    public init(positionMS: Int, durationMS: Int, isPaused: Bool, speed: Double, observedAt: ContinuousClock.Instant) {
        self.positionMS = positionMS
        self.durationMS = durationMS
        self.isPaused = isPaused
        self.speed = speed
        self.observedAt = observedAt
    }

    public func position(at time: ContinuousClock.Instant, freshness: Duration = .seconds(45)) -> Int {
        let span = max(.zero, min(observedAt.duration(to: time), freshness))
        let parts = span.components
        let elapsedMS = Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
        let advance = isPaused ? 0 : elapsedMS * speed
        return Int(min(Double(durationMS), max(0, Double(positionMS) + advance)))
    }

    public func isStale(at time: ContinuousClock.Instant) -> Bool {
        observedAt.duration(to: time) >= .seconds(45)
    }
}
