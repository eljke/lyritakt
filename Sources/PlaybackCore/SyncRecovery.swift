import Foundation

/// Local retry policy. Server Retry-After is handled separately by the caller.
public struct ReconnectBackoff: Sendable {
    public private(set) var consecutiveFailures = 0

    public init() {}

    public mutating func reset() { consecutiveFailures = 0 }

    public mutating func nextDelay(jitter: Double) -> Duration {
        consecutiveFailures = min(6, consecutiveFailures + 1)
        let noise = jitter.isFinite ? max(0, min(1, jitter)) : 0
        return .seconds(min(60, pow(2, Double(consecutiveFailures)) + noise))
    }
}

/// Server-directed windows survive UI reconnects and app relaunches.
public enum YnisonRetryWindow {
    // Ynison may return hour-long go-away windows for transient unavailability.
    // Probe gently once per minute instead of making the observer disappear for an hour.
    public static let maximumGoAwayProbeSeconds = 60
    public static func serverDelay(goAway: Int, ladder: [Int], isLimited: Bool, code: Int?) -> Int? {
        // A server go-away must never be shortened to the local backoff cap.
        let first = ladder.filter { $0 > 0 }.min() ?? 0
        let backoff = first / 1000 + (first % 1000 == 0 ? 0 : 1)
        let fallback = isLimited ? 60 : (code == 500140000 && goAway <= 0 ? 300 : 0)
        let boundedGoAway = min(max(0, goAway), maximumGoAwayProbeSeconds)
        let seconds = max(max(boundedGoAway, backoff), fallback)
        return seconds > 0 ? seconds : nil
    }

    public static func deadline(now: Date, current: Date?, delay: Int) -> Date {
        max(current ?? now, now.addingTimeInterval(Double(max(0, delay))))
    }

    public static func remaining(until: Date?, now: Date) -> Int {
        guard let until else { return 0 }
        let seconds = until.timeIntervalSince(now)
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return Int(min(seconds.rounded(.up), Double(Int32.max)))
    }
}

/// Aggregate local observations, deliberately without track or device identities.
public struct SyncRecoveryMetrics: Equatable, Codable, Sendable {
    public private(set) var connectionAttempts = 0
    public private(set) var receivedFrames = 0
    public private(set) var idleTimeouts = 0
    public private(set) var transientFailures = 0
    public private(set) var throttles = 0
    public private(set) var terminalFailures = 0
    public private(set) var anchorComparisons = 0
    public private(set) var largeCorrections = 0
    public private(set) var lastCorrectionMS: Int?
    public private(set) var maximumAbsoluteCorrectionMS: Int?

    public init() {}

    public mutating func recordAttempt() { connectionAttempts += 1 }
    public mutating func recordFrame() { receivedFrames += 1 }

    public mutating func recordFailure(_ failure: YnisonFailure) {
        switch failure {
        case .idle: idleTimeouts += 1
        case .unavailable: transientFailures += 1
        case .throttled: throttles += 1
        case .unauthorized, .displaced, .invalidResponse: terminalFailures += 1
        }
    }

    /// The caller compares anchors only for the same selected source and track.
    /// This is a prediction residual, not an audio or network-latency measurement.
    public mutating func recordCorrection(previous: PlaybackAnchor, received: PlaybackAnchor) {
        guard previous.durationMS > 0, previous.durationMS <= 604_800_000,
              previous.durationMS == received.durationMS,
              previous.speed.isFinite, previous.speed >= 0, previous.speed <= 16,
              received.speed.isFinite, received.speed >= 0, received.speed <= 16,
              (0...received.durationMS).contains(received.positionMS),
              (0...previous.durationMS).contains(previous.positionMS),
              previous.observedAt <= received.observedAt,
              !previous.isStale(at: received.observedAt)
        else { return }
        let predicted = previous.position(at: received.observedAt)
        let difference = received.positionMS - predicted
        anchorComparisons += 1
        lastCorrectionMS = difference
        maximumAbsoluteCorrectionMS = max(maximumAbsoluteCorrectionMS ?? 0, abs(difference))
        if abs(difference) >= 1000 { largeCorrections += 1 }
    }
}
