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

    public var isValid: Bool {
        (1...604_800_000).contains(durationMS) &&
            (0...durationMS).contains(positionMS) &&
            speed.isFinite && (0...16).contains(speed)
    }

    public func position(at time: ContinuousClock.Instant, freshness: Duration = .seconds(45)) -> Int {
        guard isValid else { return 0 }
        let span = max(.zero, min(observedAt.duration(to: time), freshness))
        let parts = span.components
        let elapsedMS = Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
        let advance = isPaused ? 0 : elapsedMS * speed
        return Int(min(Double(durationMS), max(0, Double(positionMS) + advance)))
    }

    public func isStale(at time: ContinuousClock.Instant) -> Bool {
        !isValid || time < observedAt || observedAt.duration(to: time) >= .seconds(45)
    }
}
