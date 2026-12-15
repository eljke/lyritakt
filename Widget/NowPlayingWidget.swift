import ActivityKit
import SwiftUI
import WidgetKit

@main
struct LyricsActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlayerActivity.self) { context in
            AdaptiveActivityCard(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    TrackCard(context: context)
                }
            } compactLeading: {
                Image(systemName: icon(context))
                    .accessibilityLabel(status(context))
            } compactTrailing: {
                if let timer = context.state.timer, !context.isStale {
                    Text(timerInterval: timer, countsDown: false).monospacedDigit().frame(width: 56)
                } else {
                    Text(context.isStale || context.state.playback == .disconnected ? status(context) : context.state.title)
                        .lineLimit(1)
                }
            } minimal: {
                Image(systemName: icon(context))
                    .accessibilityLabel(status(context))
            }
        }
        .supplementalActivityFamilies([.small])
    }
}

private struct AdaptiveActivityCard: View {
    @Environment(\.activityFamily) private var family
    let context: ActivityViewContext<PlayerActivity>

    var body: some View {
        Group {
            if PlayerActivity.labLyricsEnabled, !context.isStale,
               context.state.playback != .disconnected, let lyrics = context.state.lyrics {
                LyricCard(lyrics: lyrics, paused: context.state.playback == .paused)
            } else {
                TrackCard(context: context)
            }
        }
        .padding(family == .small ? 6 : 12)
    }
}

private struct LyricCard: View {
    let lyrics: PlayerActivity.Lyrics
    let paused: Bool

    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 3) {
                if let previous = lyrics.previous, !previous.isEmpty { neighbor(previous) }
                current
                if let next = lyrics.next, !next.isEmpty { neighbor(next) }
            }.fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 3) {
                current
                if let next = lyrics.next, !next.isEmpty { neighbor(next) }
            }.fixedSize(horizontal: false, vertical: true)
            current
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var current: some View {
        HStack(alignment: .top, spacing: 4) {
            if paused { Image(systemName: "pause.fill").font(.caption2).accessibilityLabel("Пауза") }
            Text(lyrics.current.map { $0.isEmpty ? "Проигрыш" : $0 } ?? "Вступление")
                .font(.headline.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .layoutPriority(1)
                .accessibilityLabel("Текущая строка: \(lyrics.current ?? "")")
        }
    }

    private func neighbor(_ line: String) -> some View {
        Text(line).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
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
                if let timer = context.state.timer {
                    Text(timerInterval: timer, countsDown: false).monospacedDigit()
                }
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
    if context.state.manual == true {
        if context.state.playback == .disconnected || (context.isStale && context.state.timer != nil) { return "Завершено" }
        return context.state.playback == .paused ? "Пауза" : "Ручной таймер"
    }
    if context.state.updatesPaused == true { return "Обновление на паузе" }
    if context.isStale { return "Откройте LyriTakt" }
    switch context.state.playback {
    case .playing: return "Сейчас играет"
    case .paused: return "Пауза"
    case .disconnected: return "Нет связи"
    case .demo: return "Демо"
    }
}

private func icon(_ context: ActivityViewContext<PlayerActivity>) -> String {
    if context.isStale || context.state.playback == .disconnected { return "clock" }
    if context.state.playback == .paused { return "pause.fill" }
    return "music.note"
}
