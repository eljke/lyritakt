import ActivityKit
import SwiftUI

// The simulator can inspect the real ActivityKit state, not just the model.
struct LabActivityInspector: View {
    @Binding var enabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button(enabled ? "Остановить тест карточки" : "Запустить тест карточки") {
                enabled.toggle()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("lab.activity.toggle")
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                let activity = Activity<PlayerActivity>.activities.first {
                    $0.activityState != .ended && $0.activityState != .dismissed
                }
                let state = activity?.content.state
                Text(state?.playback.rawValue ?? "none")
                    .accessibilityIdentifier("lab.activity.playback")
                Text(state?.lyrics?.current ?? "—")
                    .accessibilityIdentifier("lab.activity.current")
            }
            .font(.caption)
        }
    }
}
