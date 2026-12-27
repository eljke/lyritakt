import ActivityKit
import Foundation
import OSLog

@MainActor
final class ActivityCard {
    private var lastState: PlayerActivity.ContentState?
    private let clock = ContinuousClock()
    private var lastUpdated: ContinuousClock.Instant?
    private var lastExpiry: Date?
    private var lastActivityID: String?
    private let log = Logger(subsystem: "net.eljke.yandexlyrics", category: "LyricActivity")

    @discardableResult
    func publish(_ proposed: PlayerActivity.ContentState, start: Bool, validFor: Duration? = nil) async throws -> Bool {
        guard !Task.isCancelled else { return false }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw Failure.disabled }
        var state = proposed
        if !PlayerActivity.labLyricsEnabled { state.lyrics = nil }
        let now = Date()
        let instant = clock.now
        let lab = PlayerActivity.labLyricsEnabled
        let defaultTTL = Duration.seconds(lab ? 8 : 45)
        let ttl = max(.zero, min(defaultTTL, validFor ?? defaultTTL))
        if ttl <= .zero {
            state = .init(title: "", artist: "", playback: .disconnected)
        }
        let duration = ttl.components
        let seconds = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
        let expiry: Date
        if !lab && state.manual == true {
            expiry = state.timer?.upperBound ?? now.addingTimeInterval(state.playback == .paused ? 3600 : 45)
        } else {
            expiry = now.addingTimeInterval(seconds)
        }
        let activity = Activity<PlayerActivity>.activities.first {
            $0.activityState != .ended && $0.activityState != .dismissed
        }
        if let activity {
            let heartbeat = lastUpdated.map { $0.duration(to: instant) >= .seconds(lab ? 4 : 20) } ?? true
            let shortened = lastExpiry.map { $0.timeIntervalSince(expiry) > 1 } ?? true
            guard lastActivityID != activity.id || lastState != state || heartbeat || shortened else { return false }
        } else if !start || state.playback == .disconnected {
            return false
        }

        // Encode only states that might actually be submitted.
        if (try JSONEncoder().encode(state)).count > 3000 { state.lyrics = nil }
        guard (try JSONEncoder().encode(state)).count <= 3000 else { throw Failure.payloadTooLarge }
        let content = ActivityContent(state: state, staleDate: expiry)
        if let activity {
            lastActivityID = activity.id
            lastState = state
            lastUpdated = instant
            lastExpiry = expiry
            await activity.update(content, alertConfiguration: nil)
        } else {
            let created = try Activity<PlayerActivity>.request(attributes: PlayerActivity(), content: content, pushType: nil)
            lastActivityID = created.id
            lastState = state
            lastUpdated = instant
            lastExpiry = expiry
        }
        log.info("Submitted state=\(state.playback.rawValue, privacy: .public) index=\(state.lyrics?.index ?? -1, privacy: .public)")
        return true
    }

    func stop() async {
        lastState = nil
        lastUpdated = nil
        lastExpiry = nil
        lastActivityID = nil
        let final = ActivityContent(state: PlayerActivity.ContentState(title: "", artist: "", playback: .disconnected),
                                    staleDate: Date())
        for activity in Activity<PlayerActivity>.activities {
            await activity.end(final, dismissalPolicy: .immediate)
        }
        log.info("Activity ended")
    }

    enum Failure: Error { case disabled, payloadTooLarge }
}
