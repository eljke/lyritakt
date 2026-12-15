import AVFoundation
import Observation
import PlaybackCore

@MainActor
@Observable
final class ParkedVideoSession {
    private(set) var player: AVPlayer?
    private(set) var cue = ""
    private(set) var status = ""
    private(set) var external = false
    private var file: URL?
    private var deadline: ContinuousClock.Instant?
    private var session = UUID()

    struct Source: Equatable {
        let palette: ArtworkPalette
        let recording: UUID
        let lyrics: UUID
        let duration: Int
        let offset: Int

        @MainActor init(_ model: PlayerModel) {
            palette = model.palette
            recording = model.recordingRevision
            lyrics = model.lyricsRevision
            duration = model.anchor?.durationMS ?? 0
            offset = model.offsetMS
        }
    }

    var armed: Bool { deadline != nil }

    func begin(_ model: PlayerModel) {
        if model.mode == .demo {
            let position = model.position(at: model.clock.now)
            model.setDemo(position: position >= model.demoAnchor.durationMS ? 0 : position, paused: true)
        }
        deadline = model.clock.now.advanced(by: .seconds(900))
    }

    func stop(_ message: String = "") {
        session = UUID()
        deadline = nil
        clearMovie()
        status = message
    }

    private func clearMovie() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil
        cue = ""
        external = false
    }

    func follow(_ model: PlayerModel, source: Source) async {
        guard let deadline, !Task.isCancelled else { return }
        let id = UUID()
        session = id
        clearMovie()
        guard let timeline = VideoTimeline(lines: model.lines, durationMS: source.duration, offsetMS: source.offset) else {
            status = "Ждём трек с текстом до 15 минут и 600 меток. Предыдущий ролик закрыт."
            return
        }
        status = "Готовим кадры по меткам LRC…"
        do {
            let url = try await ProbeMovie.make(timeline: timeline, palette: source.palette)
            guard !Task.isCancelled, session == id, Source(model) == source, model.clock.now < deadline else {
                try? FileManager.default.removeItem(at: url)
                if session == id && model.clock.now >= deadline { stop("Время показа истекло") }
                return
            }
            file = url
            let video = AVPlayer(url: url)
            video.isMuted = true
            video.allowsExternalPlayback = true
            video.audiovisualBackgroundPlaybackPolicy = .pauses
            video.preventsDisplaySleepDuringVideoPlayback = false
            var previousRate: Float?
            var lastCorrection: ContinuousClock.Instant?
            while !Task.isCancelled && session == id && Source(model) == source {
                let now = model.clock.now
                guard now < deadline else { stop("Время показа истекло"); return }
                guard let target = timeline.target(anchor: model.anchor, at: now,
                                                   freshness: .seconds(model.mode == .demo ? 86400 : 45)) else {
                    if model.mode == .ynison && timeline.waitingForNextTrack(anchor: model.anchor, at: now) {
                        if video.currentItem != nil {
                            video.pause()
                            video.replaceCurrentItem(with: nil)
                            player = nil
                            cue = ""
                            external = false
                            previousRate = nil
                            status = "Ждём следующую запись"
                        }
                        try await Task.sleep(for: .milliseconds(150))
                        continue
                    }
                    stop("Конец записи или потеря позиции. Показ остановлен.")
                    return
                }
                if video.currentItem == nil {
                    video.replaceCurrentItem(with: AVPlayerItem(url: url))
                }
                if video.status == .failed || video.currentItem?.status == .failed {
                    stop("Не удалось воспроизвести видео. Проверьте маршрут и повторите показ.")
                    return
                }
                if external && !video.isExternalPlaybackActive {
                    stop("Внешний маршрут отключён")
                    return
                }
                external = video.isExternalPlaybackActive
                if video.currentItem?.status == .failed { stop("Не удалось воспроизвести видео"); return }
                let actual = video.currentTime().seconds * 1000
                let drift = abs(actual - Double(target.positionMS))
                let canCorrect = lastCorrection.map { $0.duration(to: now) >= .milliseconds(750) } ?? true
                if previousRate != target.rate || !actual.isFinite || (canCorrect && drift > (target.rate == 0 ? 20 : 350)) {
                    video.pause()
                    let time = CMTime(value: Int64(target.positionMS), timescale: 1000)
                    let completed = await video.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
                    guard !Task.isCancelled, session == id, Source(model) == source else { return }
                    guard completed else { stop("Не удалось выставить позицию видео"); return }
                    lastCorrection = model.clock.now
                    video.rate = target.rate
                    previousRate = target.rate
                }
                cue = target.window.current.flatMap { $0.isEmpty ? nil : $0 } ?? "♪"
                if player == nil { player = video }
                status = external ? "Внешний маршрут активен. Проверьте экран автомобиля." : "Локальный показ на iPhone"
                try await Task.sleep(for: .milliseconds(150))
            }
        } catch {
            if !Task.isCancelled && session == id { stop("Не удалось подготовить показ. Проверьте запись и повторите.") }
        }
    }
}
