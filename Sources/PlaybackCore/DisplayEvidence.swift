import Foundation

/// User observations, not vehicle state or permission to display lyrics.
public struct DisplayEvidence: Equatable, Sendable {
    public enum Observation: String, CaseIterable, Sendable {
        case notTested, absent, present
    }

    public enum VideoFinding: String, Sendable {
        case unverified
        case routeNotFound
        case routeOnly
        case visualOnly
        case observedExternalVideo
    }

    public var carPlayAudio: Observation = .notTested
    public var metadataCard: Observation = .notTested
    public var videoRoute: Observation = .notTested
    public var visibleVideo: Observation = .notTested
    public var externalPlaybackReported = false

    public init() {}

    public var videoFinding: VideoFinding {
        if videoRoute == .present && visibleVideo == .present && externalPlaybackReported {
            return .observedExternalVideo
        }
        if visibleVideo == .present { return .visualOnly }
        if videoRoute == .present || externalPlaybackReported { return .routeOnly }
        if videoRoute == .absent { return .routeNotFound }
        return .unverified
    }
}
