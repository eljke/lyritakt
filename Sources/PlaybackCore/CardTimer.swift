import Foundation

public struct CardTimer: Sendable {
    public let start: Date
    public let end: Date

    public init?(anchor: PlaybackAnchor, at now: ContinuousClock.Instant, date: Date) {
        guard anchor.isValid, !anchor.isPaused, anchor.speed == 1, now >= anchor.observedAt else { return nil }
        let position = anchor.position(at: now, freshness: .seconds(86400))
        guard position < anchor.durationMS else { return nil }
        start = date.addingTimeInterval(-Double(position) / 1000)
        end = start.addingTimeInterval(Double(anchor.durationMS) / 1000)
    }
}
