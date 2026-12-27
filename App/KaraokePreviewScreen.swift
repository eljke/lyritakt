import PlaybackCore
import SwiftUI
import UniformTypeIdentifiers
import UIKit

private enum KaraokeTheme: String, CaseIterable {
    case automatic, midnight, graphite, highContrast

    var title: String {
        switch self {
        case .automatic: return "Обложка"
        case .midnight: return "Синий"
        case .graphite: return "Графит"
        case .highContrast: return "Контрастный"
        }
    }

    var topColor: Color {
        switch self {
        case .automatic, .midnight: return Color(red: 0.09, green: 0.14, blue: 0.24)
        case .graphite: return Color(white: 0.15)
        case .highContrast: return .black
        }
    }

    var accent: Color { self == .highContrast ? .yellow : .cyan }
    var neighbor: Color { self == .highContrast ? .white.opacity(0.85) : .secondary }
}

private enum KaraokeTextScale: String, CaseIterable {
    case normal, large, extraLarge
    var title: String {
        switch self {
        case .normal: return "Обычный"
        case .large: return "Крупный"
        case .extraLarge: return "Очень крупный"
        }
    }
    var factor: CGFloat {
        switch self {
        case .normal: return 1
        case .large: return 1.2
        case .extraLarge: return 1.45
        }
    }
}

@MainActor
struct KaraokePreviewScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var lyricSize = 36.0

    let model: PlayerModel
    @State private var frame: KaraokeFrame?
    @State private var controlStarted: ContinuousClock.Instant?
    @AppStorage("karaoke.theme") private var theme: KaraokeTheme = .automatic
    private var accent: Color { theme == .automatic ? model.palette.highlight.color : theme.accent }
    @AppStorage("karaoke.textScale") private var textScale: KaraokeTextScale = .normal
    @AppStorage("karaoke.showPrevious") private var showPrevious = true
    @AppStorage("karaoke.showNext") private var showNext = true
    @AppStorage("karaoke.showProgress") private var showProgress = true

    private var compact: Bool { verticalSizeClass == .compact }
    private var visibleFrame: KaraokeFrame? { scenePhase == .active ? frame : nil }

    var body: some View {
        VStack(spacing: compact ? 8 : 18) {
            header
            if let value = visibleFrame {
                ScrollView {
                    lyrics(value)
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .defaultScrollAnchor(.center)
                if value.durationMS > 0 { controls(value) }
            } else {
                Spacer()
                Text("Синхронизация…")
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(.horizontal, compact ? 28 : 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            LinearGradient(colors: [theme == .automatic ? model.palette.background.color : theme.topColor, .black],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea()
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: model.palette)
        .preferredColorScheme(.dark)
        .task(id: scenePhase) {
            guard scenePhase == .active else {
                frame = nil
                controlStarted = nil
                return
            }
            await sample()
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.title)
                    .font(.headline)
                    .lineLimit(2)
                Text(model.byline.isEmpty ? model.mode.label : model.byline)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Menu {
                Picker("Оформление", selection: $theme) {
                    ForEach(KaraokeTheme.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Размер текста", selection: $textScale) {
                    ForEach(KaraokeTextScale.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Toggle("Предыдущая строка", isOn: $showPrevious)
                Toggle("Следующая строка", isOn: $showNext)
                Toggle("Прогресс строки", isOn: $showProgress)
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Оформление караоке")
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Закрыть караоке")
        }
    }

    private func lyrics(_ value: KaraokeFrame) -> some View {
        VStack(alignment: .center, spacing: compact ? 10 : 24) {
            if showPrevious, !compact, let previous = value.previous, !previous.isEmpty {
                Text(previous)
                    .font(.title3)
                    .foregroundStyle(theme.neighbor)
                    .accessibilityLabel("Предыдущая строка. \(previous)")
            }
            Text(currentText(value))
                .font(.system(size: lyricSize * textScale.factor, weight: .bold, design: .rounded))
                .foregroundStyle(value.phase == .singing ? (theme == .automatic ? accent : Color.white) : Color.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("karaoke.current")
                .id(value.index)
            if showProgress, value.phase == .singing {
                ProgressView(value: value.cueProgress)
                    .tint(accent)
                    .frame(maxWidth: 260)
                    .accessibilityLabel("Прогресс строки")
            }
            if showNext, let next = value.next, !next.isEmpty {
                Text(next)
                    .font(.title3)
                    .foregroundStyle(theme.neighbor)
                    .accessibilityLabel("Следующая строка. \(next)")
            }
        }
        .multilineTextAlignment(.center)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: value.index)
    }

    private func currentText(_ value: KaraokeFrame) -> String {
        switch value.phase {
        case .singing: return value.current ?? ""
        case .instrumental: return "Проигрыш"
        case .beforeFirstLine: return "Вступление"
        case .finished: return "Песня закончилась"
        case .noLyrics: return "Текст пока недоступен"
        case .disconnected: return "Восстанавливаем связь…"
        }
    }

    @ViewBuilder
    private func controls(_ value: KaraokeFrame) -> some View {
        VStack(spacing: 5) {
            if model.usesTimer {
                Slider(value: Binding(
                    get: { Double(value.positionMS) },
                    set: { updateDemo(position: Int($0), paused: model.demoAnchor.isPaused) }
                ), in: 0...Double(value.durationMS))
                .accessibilityIdentifier("karaoke.seek")
                .accessibilityLabel("Позиция песни")
                HStack {
                    Button {
                        updateDemo(position: max(0, model.position(at: model.clock.now) - 5000),
                                   paused: model.demoAnchor.isPaused)
                    } label: { Image(systemName: "gobackward.5") }
                    .accessibilityLabel("Назад 5 секунд")
                    Button {
                        let position = model.position(at: model.clock.now)
                        let ended = position >= model.demoAnchor.durationMS
                        updateDemo(position: ended ? 0 : position,
                                   paused: ended ? false : !model.demoAnchor.isPaused)
                    } label: {
                        Label(value.phase == .finished ? "Повторить" : (value.paused ? "Продолжить" : "Пауза"),
                              systemImage: value.paused || value.phase == .finished ? "play.fill" : "pause.fill")
                    }
                    .accessibilityIdentifier("karaoke.playPause")
                    Button {
                        updateDemo(position: min(model.demoAnchor.durationMS, model.position(at: model.clock.now) + 5000),
                                   paused: model.demoAnchor.isPaused)
                    } label: { Image(systemName: "goforward.5") }
                    .accessibilityLabel("Вперёд 5 секунд")
                    LineSyncButton(model: model).labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
            } else {
                ProgressView(value: Double(value.positionMS), total: Double(value.durationMS))
                Text(value.paused ? "Пауза в Яндекс Музыке" : "Яндекс Музыка")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text(formatTime(value.positionMS))
                Spacer()
                Text(formatTime(value.durationMS))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private func formatTime(_ milliseconds: Int) -> String {
        Duration.milliseconds(milliseconds).formatted(.time(pattern: .minuteSecond))
    }

    private func updateDemo(position: Int, paused: Bool) {
        guard model.usesTimer, scenePhase == .active else { return }
        controlStarted = model.clock.now
        model.setDemo(position: position, paused: paused)
    }

    private func sample() async {
        var monitor = KaraokeTimingMonitor()
        var previousRevision: UUID?
        var previousSource: String?
        model.karaokeSource = model.mode == .manual ? .manual : (model.mode == .demo ? .demo : .ynison)
        model.karaokeStatistics = monitor.statistics
        model.karaokeDelay = nil
        while !Task.isCancelled && scenePhase == .active {
            let now = model.clock.now
            let lines = model.lines
            let source = model.mode.rawValue + "/" + (model.track?.id ?? "")
            let revision = model.lyricsRevision
            if previousSource != source || previousRevision != revision {
                monitor = KaraokeTimingMonitor()
                previousSource = source
                previousRevision = revision
            }
            let anchor = model.anchor
            let next = KaraokeFrame.make(lines: lines, anchor: anchor, offsetMS: model.offsetMS, at: now,
                                         freshness: model.usesTimer ? .seconds(86_400) : .seconds(45))
            monitor.record(frame: next, anchor: anchor, offsetMS: model.offsetMS)
            let summary = monitor.statistics
            if model.karaokeStatistics != summary { model.karaokeStatistics = summary }
            if frame != next { frame = next }
            if let controlStarted {
                let elapsed = controlStarted.duration(to: now).components
                model.karaokeDelay = max(0, Int(Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15))
                self.controlStarted = nil
            }
            do {
                try await Task.sleep(for: KaraokeSamplingPolicy.delay(frame: next, lines: lines, speed: anchor?.speed ?? 0))
            } catch { return }
        }
    }
}
