import ActivityKit
import Foundation
import OSLog

@MainActor
final class ActivityCard {
    private var lastState: PlayerActivity.ContentState?
    private var lastUpdated = Date.distantPast
    private let log = Logger(subsystem: "net.eljke.yandexlyrics", category: "LyricActivity")

    @discardableResult
    func publish(_ proposed: PlayerActivity.ContentState, start: Bool) async throws -> Bool {
        guard !Task.isCancelled else { return false }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw Failure.disabled }
        var state = proposed
        if !PlayerActivity.labLyricsEnabled { state.lyrics = nil }
        // Leave headroom for ActivityKit's combined 4 KB budget.
        if (try JSONEncoder().encode(state)).count > 3000 { state.lyrics = nil }
        guard (try JSONEncoder().encode(state)).count <= 3000 else { throw Failure.payloadTooLarge }

        let now = Date()
        let lab = PlayerActivity.labLyricsEnabled
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(lab ? 8 : 45))
        if let activity = Activity<PlayerActivity>.activities.first(where: {
            $0.activityState != .ended && $0.activityState != .dismissed
        }) {
            guard lastState != state || now.timeIntervalSince(lastUpdated) >= (lab ? 4 : 20) else { return false }
            lastState = state
            lastUpdated = now
            await activity.update(content, alertConfiguration: nil)
        } else if start {
            _ = try Activity<PlayerActivity>.request(attributes: PlayerActivity(), content: content, pushType: nil)
            lastState = state
            lastUpdated = now
        } else { return false }
        log.info("Submitted state=\(state.playback.rawValue, privacy: .public) index=\(state.lyrics?.index ?? -1, privacy: .public)")
        return true
    }

    func stop() async {
        lastState = nil
        lastUpdated = .distantPast
        for activity in Activity<PlayerActivity>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        log.info("Activity ended")
    }

    enum Failure: Error { case disabled, payloadTooLarge }
}
