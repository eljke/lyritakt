import ActivityKit
import SwiftUI
import WidgetKit

@main
struct LyricsActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlayerActivity.self) { context in
            TrackCard(context: context)
                .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    TrackCard(context: context)
                }
            } compactLeading: {
                Image(systemName: icon(context))
                    .accessibilityLabel(status(context))
            } compactTrailing: {
                Text(context.isStale ? "Пауза связи" : context.state.title)
                    .lineLimit(1)
            } minimal: {
                Image(systemName: icon(context))
                    .accessibilityLabel(status(context))
            }
        }
        .supplementalActivityFamilies([.small])
    }
}

private struct TrackCard: View {
    let context: ActivityViewContext<PlayerActivity>

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(status(context), systemImage: icon(context))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if !context.isStale && context.state.playback != .disconnected {
                Text(context.state.title)
                    .font(.headline)
                    .lineLimit(1)
                if !context.state.artist.isEmpty {
                    Text(context.state.artist)
                        .font(.caption)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private func status(_ context: ActivityViewContext<PlayerActivity>) -> String {
    if context.isStale { return "Данные устарели" }
    switch context.state.playback {
    case .playing: return "Сейчас играет"
    case .paused: return "Пауза"
    case .disconnected: return "Связь приостановлена"
    case .demo: return "Демонстрация"
    }
}

private func icon(_ context: ActivityViewContext<PlayerActivity>) -> String {
    if context.isStale || context.state.playback == .disconnected { return "clock" }
    if context.state.playback == .paused { return "pause.fill" }
    return "music.note"
}
