import ActivityKit
import Foundation

@MainActor
final class ActivityCard {
    private var lastState: PlayerActivity.ContentState?
    private var lastUpdated = Date.distantPast

    func publish(_ state: PlayerActivity.ContentState, start: Bool) async throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            throw Failure.disabled
        }
        let now = Date()
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(45))
        if let activity = Activity<PlayerActivity>.activities.first {
            guard activity.activityState != .ended && activity.activityState != .dismissed else { return }
            guard lastState != state || now.timeIntervalSince(lastUpdated) >= 20 else { return }
            lastState = state
            lastUpdated = now
            await activity.update(content, alertConfiguration: nil)
        } else if start {
            _ = try Activity<PlayerActivity>.request(attributes: PlayerActivity(), content: content, pushType: nil)
            lastState = state
            lastUpdated = now
        }
    }

    func stop() async {
        lastState = nil
        for activity in Activity<PlayerActivity>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    enum Failure: Error { case disabled }
}
