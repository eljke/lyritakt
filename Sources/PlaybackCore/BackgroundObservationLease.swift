import Foundation

/// A short-lived diagnostic permission, not a parking interlock.
public struct BackgroundObservationLease: Sendable {
    public static let maxSampleAge: Duration = .seconds(10)
    public private(set) var expiration: ContinuousClock.Instant?

    public init() {}

    public mutating func record(_ evidence: MotionEvidence, sampleAge: TimeInterval, at now: ContinuousClock.Instant) {
        expiration = nil
        guard evidence == .noMotionDetected, sampleAge.isFinite,
              sampleAge >= -1, sampleAge < 10 else { return }
        expiration = now.advanced(by: .seconds(10 - max(0, sampleAge)))
    }

    public mutating func revoke() {
        expiration = nil
    }

    public func remaining(at now: ContinuousClock.Instant) -> Duration {
        guard let expiration else { return .zero }
        return max(.zero, now.duration(to: expiration))
    }

    public func allowsObservation(at now: ContinuousClock.Instant) -> Bool {
        remaining(at: now) > .zero
    }
}
