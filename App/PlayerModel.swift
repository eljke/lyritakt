import ActivityKit
import Observation
import PlaybackCore
import SwiftUI
import UIKit

@MainActor
@Observable
final class PlayerModel {
    enum Mode: String, CaseIterable, Identifiable {
        case ynison, manual, demo

        var id: Self { self }

        var label: String {
            switch self {
            case .demo: return "Демо"
            case .manual: return "Вручную"
            case .ynison: return "Яндекс Музыка"
            }
        }
    }

    var usesTimer: Bool { mode != .ynison }
    var hasSong: Bool { mode == .demo || (mode == .manual ? hasPreview : track != nil) }
    var karaokeStatistics = KaraokeTimingMonitor().statistics
    var karaokeDelay: Int?
    var karaokeSource: KaraokeDiagnosticReport.Source = .demo

    let catalog = TrackCatalog()
    let motionProbe = MotionProbe()
    private var previewTrack: CatalogTrack?
    private var remoteTrack: CatalogTrack?
    private(set) var lyricsRevision = UUID()
    private(set) var recordingRevision = UUID()
    private(set) var syncMetrics = SyncRecoveryMetrics()
    private var waitingForUnlock = false
    private var onlineLines: [TimedLine] = [] {
        didSet { if oldValue != onlineLines { lyricsRevision = UUID() } }
    }
    private(set) var searchStatus = ""
    var lyricsDurationWarning: String {
        guard mode == .ynison, let recording = remoteTrack?.recording, let anchor = remoteAnchor,
              abs(recording.durationMS - anchor.durationMS) > 2000 else { return "" }
        return "Длительность в плеере и каталоге различается. Текст может идти не в такт."
    }
    let originalLyrics = YandexLyricsProvider()
    var autoSearch = UserDefaults.standard.bool(forKey: "lrclib.optIn") {
        didSet {
            UserDefaults.standard.set(autoSearch, forKey: "lrclib.optIn")
            onlineLines = []
            searchStatus = ""
            if importedTrackID == nil { offsetMS = 0 }
        }
    }
    var lyricsLabel: String {
        if mode == .demo { return "Демо" }
        if mode == .manual { return previewTrack != nil ? "LRCLIB" : "Мой текст" }
        if importedTrackID != nil && track != nil { return "Мой текст" }
        if !onlineLines.isEmpty { return networkSource == .yandex ? "Яндекс Музыка" : "LRCLIB" }
        return autoSearch ? "Нет синхронного текста" : "Автопоиск выключен"
    }
    private var networkSource: LyricsSource = .none
    var hasOnlineLyrics: Bool { !onlineLines.isEmpty }
    private var visualTrack: CatalogTrack? { mode == .manual ? previewTrack : (mode == .ynison ? remoteTrack : nil) }
    private var cachedArtwork: Artwork?
    var cover: URL? { visualTrack?.cover }
    var artwork: Artwork? { cachedArtwork?.url == cover ? cachedArtwork : nil }
    var palette: ArtworkPalette { visualTrack?.palette ?? artwork?.fallback ?? .neutral }

    func loadArtwork() async {
        guard let url = cover else { cachedArtwork = nil; return }
        guard artwork == nil, let data = try? await catalog.coverData(url), !Task.isCancelled else { return }
        let result = await Artwork.decode(data, url: url, sample: visualTrack?.palette == nil)
        guard !Task.isCancelled, url == cover else { return }
        cachedArtwork = result
    }
    private var preview: [TimedLine] = [] {
        didSet { if oldValue != preview { lyricsRevision = UUID() } }
    }
    var hasPreview: Bool { !preview.isEmpty }
    private var demoDuration: Int {
        if mode == .demo { return 24_000 }
        return previewTrack?.recording.durationMS ?? preview.last.map { $0.startMS + 10_000 } ?? 24_000
    }
    private static let demoLyrics = """
    [00:00.00]Город тихо гасит окна
    [00:04.00]Синий свет скользит по крышам
    [00:08.00]Дождь читает названия улиц
    [00:12.00]За стеклом плывёт трамвай
    [00:16.00]У последней остановки
    [00:20.00]Тишина берёт аккорд
    """

    var mode: Mode = .demo {
        didSet {
            guard oldValue != mode else { return }
            resetRemote()
            recordingRevision = UUID()
            if usesTimer { setDemo(position: 0, paused: mode == .manual) }
        }
    }
    private(set) var hasToken = false
    private(set) var connectionID = UUID()
    private(set) var remoteStatus = "Подключите Яндекс Музыку"
    private(set) var devices: [YnisonWire.Device] = []
    private(set) var knownIOSCount = 0
    private(set) var queueSearchLink: String?
    private(set) var inferredFromStatus = false
    private(set) var lastYnisonStateSummary = ""
    private(set) var lastYnisonDiagnostic: YnisonDiagnostic?
    private(set) var preferredPhone = ""
    var anyPlaybackDevice = UserDefaults.standard.bool(forKey: "ynison.anyPlaybackDevice") {
        didSet {
            guard oldValue != anyPlaybackDevice else { return }
            UserDefaults.standard.set(anyPlaybackDevice, forKey: "ynison.anyPlaybackDevice")
            ynisonLog.event("filter anyDevice=\(anyPlaybackDevice)")
            if mode == .ynison && hasToken { refreshSelection() }
        }
    }
    var useMobileYnisonProfile = UserDefaults.standard.bool(forKey: "ynison.experimentalMobileProfile") {
        didSet {
            guard oldValue != useMobileYnisonProfile else { return }
            UserDefaults.standard.set(useMobileYnisonProfile, forKey: "ynison.experimentalMobileProfile")
            ynisonLog.event("profile changed mobile=\(useMobileYnisonProfile)")
            lastState = nil
            accountPlaybackTracker.reset()
            if mode == .ynison && hasToken { reconnect() }
        }
    }
    private(set) var ynisonLog = YnisonJournal()
    func clearYnisonLog() {
        ynisonLog = YnisonJournal()
        logContext("journal cleared")
    }
    func markYnisonLog() { logContext("manual test marker") }
    func logContext(_ event: String) {
        ynisonLog.event("\(event) mode=\(mode.rawValue) tokenPresent=\(hasToken) mobile=\(useMobileYnisonProfile) anyDevice=\(anyPlaybackDevice) terminal=\(terminal) wait=\(retryRemaining())s frames=\(syncMetrics.receivedFrames)")
        if let diagnostic = lastYnisonDiagnostic {
            ynisonLog.event("last error stage=\(diagnostic.stage) reason=\(diagnostic.reason) action=\(diagnostic.failure)")
        }
    }
    private(set) var track: YnisonWire.Track?
    private(set) var artist = ""
    private(set) var remoteAnchor: PlaybackAnchor?
    private var demoTimer: CardTimer?
    private(set) var demoAnchor: PlaybackAnchor
    private(set) var importedTrackID: String?
    private(set) var offsetMS = 0

    let clock = ContinuousClock()
    private let service = YnisonService()
    private static func observerID(mobile: Bool) -> String {
        let key = mobile ? "ynison.observerID.mobile.v1" : "ynison.observerID.web.v1"
        if let saved = UserDefaults.standard.string(forKey: key), UUID(uuidString: saved) != nil {
            return saved
        }
        let id = UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: key)
        return id
    }
    private let demoLines = (try? LRC.parse(PlayerModel.demoLyrics)) ?? []
    private let library = LyricsLibrary(directory: URL.applicationSupportDirectory.appendingPathComponent("LocalLyrics"))
    private var importedText = ""
    var libraryMessage = ""
    private var importedLines: [TimedLine] = [] {
        didSet { if oldValue != importedLines { lyricsRevision = UUID() } }
    }
    private static let retryKey = "ynison.serverNotBefore.v1"
    private var retryDate: Date? = UserDefaults.standard.object(forKey: retryKey) as? Date
    private var retryMonotonic: ContinuousClock.Instant?
    private var nextDial: ContinuousClock.Instant?
    private var retryBackoff = ReconnectBackoff()
    private var lastState: YnisonWire.State?
    private var observingID: UUID?

    func retryRemaining(at date: Date = Date()) -> Int {
        let wall = YnisonRetryWindow.remaining(until: retryDate, now: date)
        guard let deadline = retryMonotonic, deadline > clock.now else { return wall }
        let seconds = clock.now.duration(to: deadline).components
        return max(wall, Int(min(seconds.seconds + (seconds.attoseconds > 0 ? 1 : 0), Int64(Int32.max))))
    }

    private func honorServerDelay(_ seconds: Int) {
        let date = YnisonRetryWindow.deadline(now: Date(), current: retryDate, delay: seconds)
        retryDate = date
        UserDefaults.standard.set(date, forKey: Self.retryKey)
        let wait = max(seconds, YnisonRetryWindow.remaining(until: date, now: Date()))
        retryMonotonic = clock.now.advanced(by: .seconds(wait))
        ynisonLog.event("server wait requested=\(seconds)s effective=\(retryRemaining())s until=\(Int(date.timeIntervalSince1970))")
    }

    private func refreshSelection() {
        guard retryRemaining() == 0, let state = lastState, let anchor = state.anchor,
              !anchor.isStale(at: clock.now) else {
            clearTrack(discardImport: false, resetTracker: false)
            return
        }
        apply(state, remember: false)
    }
    private var activeSourceID: String?
    private var accountPlaybackTracker = YnisonWire.AccountPlaybackTracker()
    private var terminal = false

    init() {
        demoAnchor = PlaybackAnchor(positionMS: 0, durationMS: 24_000, isPaused: false, speed: 1, observedAt: clock.now)
        demoTimer = CardTimer(anchor: demoAnchor, at: clock.now, date: Date())
        hasToken = (try? TokenVault.read()) != nil
        mode = .ynison
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains(where: { ["--ui-demo", "--ui-long-cues", "--carplay-demo", "--render-demo-video"].contains($0) }) {
            mode = .demo
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-offline-queue") {
            let frame = """
            {"devices":[{"info":{"device_id":"test","type":"IOS"},"is_offline":true}],
             "player_state":{"player_queue":{"playable_list":[{"playable_id":"11","playable_type":"TRACK"}]}}}
            """
            hasToken = true
            terminal = true
            if let state = try? YnisonWire.state(from: Data(frame.utf8), observedAt: clock.now) {
                apply(state)
            }
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-manual") { mode = .manual }
        if ProcessInfo.processInfo.arguments.contains("--ui-long-cues") {
            try? openPreview("""
            [00:00.00]Test cue A
            [00:04.00]Test cue B
            [01:00.00]Test cue C
            [01:50.00]Test cue D
            """)
            if let variant = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--palette-") }) {
                let base = ["--palette-warm": "#ef5020", "--palette-cool": "#207fff"][variant]
                let track = Recording(title: "Тест цвета", artist: "Синтетический пример", album: "Demo", durationMS: 120000)
                openSong(CatalogTrack(recording: track, cover: nil, palette: ArtworkPalette(average: base, accent: base)), lines: preview)
            }
        }
        #endif
    }

    var anchor: PlaybackAnchor? { usesTimer ? (hasSong ? demoAnchor : nil) : remoteAnchor }
    var lines: [TimedLine] {
        if mode == .demo { return demoLines }
        if mode == .manual { return preview }
        return importedTrackID == track?.id && track != nil ? importedLines : onlineLines
    }
    var title: String {
        if mode == .demo { return "Синий фонарь" }
        if mode == .manual { return previewTrack?.recording.title ?? "Мой текст" }
        return remoteTrack?.recording.title ?? track?.title.nonEmpty ?? "Ожидание трека"
    }
    var byline: String {
        if mode == .demo { return "Пример песни" }
        if mode == .manual { return previewTrack?.recording.artist ?? "Ручной таймер" }
        return artist
    }

    func position(at time: ContinuousClock.Instant) -> Int {
        usesTimer
            ? demoAnchor.position(at: time, freshness: .seconds(86_400))
            : remoteAnchor?.position(at: time) ?? 0

    }

    func openPreview(_ text: String) throws {
        let parsed = try LRC.parse(text)
        guard parsed.contains(where: { !$0.text.isEmpty }) else { throw ImportFailure.noTimestamps }
        mode = .manual
        previewTrack = nil
        preview = parsed
        setDemo(position: 0, paused: true)
    }

    func openSong(_ song: CatalogTrack, lines: [TimedLine]) {
        mode = .manual
        previewTrack = song
        preview = lines
        setDemo(position: 0, paused: true)
    }

    func closePreview() {
        previewTrack = nil
        preview = []
        setDemo(position: 0, paused: true)
    }

    func setDemo(position: Int, paused: Bool) {
        demoAnchor = PlaybackAnchor(positionMS: min(max(0, position), demoDuration), durationMS: demoDuration,
                                    isPaused: paused, speed: 1, observedAt: clock.now)
        demoTimer = CardTimer(anchor: demoAnchor, at: clock.now, date: Date())
    }

    func setOffset(_ value: Int) {
        offsetMS = max(-5000, min(5000, value))
        if let id = importedTrackID { saveLyrics(for: id) }
    }

    private func saveLyrics(for id: String) {
        do {
            try library.save(importedText, trackID: id, offsetMS: offsetMS)
            libraryMessage = ""
        } catch {
            libraryMessage = "Не удалось сохранить текст. Он доступен до смены песни."
        }
    }

    func eraseLibrary() throws {
        try library.removeAll()
        discardLyrics()
        recordingRevision = UUID()
    }

    func saveToken(_ input: String) throws {
        _ = try TokenVault.save(input)
        hasToken = true
        resetRemote()
        mode = .ynison
    }

    func logout() throws {
        try TokenVault.remove()
        hasToken = false
        clearYnisonLog()
        autoSearch = false
        anyPlaybackDevice = false
        resetRemote()
    }

    func choosePhone(_ id: String) {
        preferredPhone = id
        ynisonLog.event("preferred phone changed; automatic=\(id.isEmpty)")
        refreshSelection()
    }

    func suspend() {
        logContext("observation suspended")
        guard mode == .ynison else { return }
        lastState = nil
        clearTrack(discardImport: false, resetTracker: false)
        if hasToken && !terminal { remoteStatus = retryRemaining() > 0 ? "Сервис просит подождать" : "Обновляем песню…" }
    }

    func reconnect() {
        logContext("manual reconnect requested")
        if retryRemaining() > 0, observingID == connectionID {
            remoteStatus = "Сервис просит подождать"
            return
        }
        lastState = nil
        clearTrack(discardImport: false, resetTracker: false)
        terminal = false
        waitingForUnlock = false
        connectionID = UUID()
    }

    func resumeAfterUnlock() {
        guard waitingForUnlock, mode == .ynison, hasToken, !terminal,
              UIApplication.shared.isProtectedDataAvailable else { return }
        waitingForUnlock = false
        connectionID = UUID()
    }

    private var remoteObservationAllowed: Bool {
        mode == .ynison && hasToken && !terminal &&
            (UIApplication.shared.applicationState != .background || motionProbe.canObserveInBackground)
    }

    func observe() async {
        logContext("observe entered")
        guard remoteObservationAllowed else { logContext("observe blocked"); return }
        let currentID = connectionID
        observingID = currentID
        defer {
            if observingID == currentID { observingID = nil }
            logContext("observe ended cancelled=\(Task.isCancelled)")
        }
        let token: String
        do {
            guard let storedToken = try TokenVault.read() else {
                hasToken = false
                remoteStatus = "Подключите Яндекс Музыку заново"
                return
            }
            token = storedToken
        } catch {
            waitingForUnlock = true
            remoteStatus = "Разблокируйте iPhone для подключения"
            return
        }

        waitingForUnlock = false
        remoteStatus = "Подключаемся…"
        while !Task.isCancelled && connectionID == currentID && remoteObservationAllowed {
            do {
                let wait = retryRemaining()
                if wait > 0 {
                    remoteStatus = "Сервис просит подождать"
                    ynisonLog.event("server cooldown active remaining=\(wait)s; network attempt suppressed")
                    try await Task.sleep(for: .seconds(min(wait, 30)))
                    continue
                }
                if retryDate != nil {
                    retryDate = nil
                    retryMonotonic = nil
                    UserDefaults.standard.removeObject(forKey: Self.retryKey)
                    ynisonLog.event("server cooldown expired; automatic retry is now permitted")
                }
                if let deadline = nextDial, clock.now < deadline {
                    ynisonLog.event("local reconnect cooldown")
                    try await clock.sleep(until: deadline)
                }
                try Task.checkCancellation()
                motionProbe.expireIfNeeded()
                guard remoteObservationAllowed, connectionID == currentID else { logContext("network attempt cancelled"); return }
                if retryRemaining() > 0 { continue }
                syncMetrics.recordAttempt()
                nextDial = clock.now.advanced(by: .seconds(5))
                ynisonLog.event("network attempt #\(syncMetrics.connectionAttempts) after cooldown")
                let profile: YnisonWire.ObserverProfile = useMobileYnisonProfile ? .mobile : .web
                let connectedAt = clock.now
                ynisonLog.event("connect profile=\(useMobileYnisonProfile ? "mobile" : "web") anyDevice=\(anyPlaybackDevice)")
                try await service.observe(token: token, deviceID: Self.observerID(mobile: useMobileYnisonProfile),
                                          profile: profile, onTrace: { [weak self] message in
                    guard let self, self.connectionID == currentID else { return }
                    self.ynisonLog.event(message)
                }) { [weak self] frame in
                    guard let self, self.connectionID == currentID, !Task.isCancelled else {
                        throw CancellationError()
                    }
                    self.motionProbe.expireIfNeeded()
                    guard self.remoteObservationAllowed else { throw CancellationError() }
                    if connectedAt.duration(to: self.clock.now) >= .seconds(60) || frame.isStatusAuthoritative { self.retryBackoff.reset() }
                    self.lastYnisonDiagnostic = nil
                    self.syncMetrics.recordFrame()
                    self.apply(frame)
                }
                ynisonLog.event("socket completed; scheduling refresh")
                nextDial = max(nextDial ?? clock.now, clock.now.advanced(by: .seconds(5)))
            } catch {
                guard !(error is CancellationError), !Task.isCancelled,
                      connectionID == currentID, remoteObservationAllowed else { return }
                let diagnostic = error as? YnisonDiagnostic
                lastYnisonDiagnostic = diagnostic
                let failure = diagnostic?.failure ?? (error as? YnisonFailure) ?? .unavailable
                syncMetrics.recordFailure(failure)
                ynisonLog.event("failure stage=\(String(describing: diagnostic?.stage)) reason=\(String(describing: diagnostic?.reason)) action=\(failure)")
                switch failure {
                case .unauthorized, .displaced, .invalidResponse:
                    clearTrack(discardImport: failure == .unauthorized)
                    terminal = true
                    switch failure {
                    case .unauthorized: remoteStatus = "Нет доступа. Проверьте подключение в настройках"
                    case .displaced: remoteStatus = "Соединение прервано. Подключитесь снова"
                    default: remoteStatus = "Не удалось прочитать ответ Яндекс Музыки"
                    }
                    return
                case .throttled(let seconds):
                    lastState = nil
                    clearTrack(discardImport: false, resetTracker: false)
                    honorServerDelay(seconds)
                    remoteStatus = "Сервис просит подождать"
                case .idle, .unavailable:
                    clearTrack(discardImport: false, resetTracker: false)
                    remoteStatus = "Восстанавливаем соединение…"
                    let delay = retryBackoff.nextDelay(jitter: Double.random(in: 0...1))
                    nextDial = max(nextDial ?? clock.now, clock.now.advanced(by: delay))
                    ynisonLog.event("local backoff=\(delay)")
                    do { try await clock.sleep(until: nextDial ?? clock.now) }
                    catch { return }
                }
            }
        }
    }

    func retryLyrics() {
        searchStatus = ""
        recordingRevision = UUID()
    }

    func loadRecording(for request: RecordingRequest) async {
        let trackID = request.trackID
        func current() -> Bool {
            !Task.isCancelled && request.accepts(session: connectionID, revision: recordingRevision,
                                                trackID: track?.id, consent: autoSearch)
        }
        guard current(), onlineLines.isEmpty else { return }
        do {
            try await Task.sleep(for: .milliseconds(350))
            guard current() else { return }
            let result: CatalogTrack
            if let remoteTrack { result = remoteTrack }
            else { result = try await catalog.track(id: trackID) }
            guard current(), remoteAnchor != nil else { return }
            remoteTrack = result
            artist = result.recording.artist
            let source = LyricsSource.choose(local: importedTrackID != nil, original: originalLyrics.available, consent: autoSearch)
            guard source == .yandex || source == .lrclib else { return }
            if source == .yandex {
                do {
                    let lines = try await originalLyrics.lines(id: trackID)
                    guard current(), importedTrackID == nil else { return }
                    onlineLines = lines
                    networkSource = .yandex
                    searchStatus = ""
                    return
                } catch LyricsFailure.missing {
                    guard current(), autoSearch, importedTrackID == nil else { return }
                } catch {
                    if current() { searchStatus = "Не удалось получить текст Яндекс Музыки" }
                    return
                }
            }
            searchStatus = "Ищем текст…"
            let lines = try await catalog.lines(for: result.recording)
            guard current(), autoSearch, importedTrackID == nil else { return }
            networkSource = .lrclib
            onlineLines = lines
            searchStatus = ""
        } catch {
            guard current(), importedTrackID == nil else { return }
            searchStatus = (error as? TrackCatalog.Failure)?.errorDescription ?? "Не удалось найти песню. Проверьте интернет."
        }
    }

    static func readLyrics(from url: URL) throws -> String {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: LRC.byteLimit + 1) ?? Data()
        guard data.count <= LRC.byteLimit, let text = String(data: data, encoding: .utf8) else {
            throw ImportFailure.invalidFile
        }
        return text
    }

    func importLyrics(from url: URL, for trackID: String) throws {
        guard track?.id == trackID else { throw ImportFailure.changedTrack }
        let text = try Self.readLyrics(from: url)
        let parsed = try LRC.parse(text)
        guard parsed.contains(where: { !$0.text.isEmpty }) else { throw ImportFailure.noTimestamps }
        onlineLines = []
        searchStatus = ""
        recordingRevision = UUID()
        importedTrackID = trackID
        importedLines = parsed
        importedText = text
        offsetMS = 0
        saveLyrics(for: trackID)
    }

    enum ImportFailure: Error {
        case changedTrack, invalidFile, noTimestamps
    }

    func activityState(forceStale: Bool) -> PlayerActivity.ContentState {
        let now = clock.now
        guard !forceStale, let anchor, anchor.isValid,
              usesTimer || (track != nil && !anchor.isStale(at: now)),
              position(at: now) < anchor.durationMS else {
            return .init(title: "", artist: "", playback: .disconnected, manual: usesTimer)
        }
        var state = PlayerActivity.ContentState(
            title: Self.bounded(title), artist: Self.bounded(usesTimer ? "" : artist),
            playback: anchor.isPaused ? .paused : (mode == .demo ? .demo : .playing))
        if usesTimer {
            state.manual = true
            if let demoTimer { state.timer = demoTimer.start...demoTimer.end }
        }
        let position = self.position(at: now)
        if PlayerActivity.labLyricsEnabled, position < anchor.durationMS,
           let window = LRC.window(in: lines, at: position + offsetMS) {
            state.lyrics = .init(index: window.index,
                                 previous: window.previous.map(Self.bounded),
                                 current: window.current.map(Self.bounded),
                                 next: window.next.map(Self.bounded))
        }
        return state
    }

    // A heartbeat must never make an old playback anchor fresh again.
    func activityValidity(inBackground: Bool) -> Duration {
        let now = clock.now
        var remaining = Duration.seconds(PlayerActivity.labLyricsEnabled ? 8 : 45)
        if mode == .ynison {
            guard let anchor = remoteAnchor else { return .zero }
            remaining = min(remaining, anchor.observedAt.advanced(by: .seconds(45)) > now
                            ? now.duration(to: anchor.observedAt.advanced(by: .seconds(45))) : .zero)
        }
        if inBackground {
            remaining = min(remaining, motionProbe.observationRemaining)
        }
        return max(.zero, remaining)
    }

    private static func bounded(_ value: String) -> String {
        String(decoding: value.utf8.prefix(220), as: UTF8.self)
    }

    private func apply(_ state: YnisonWire.State, remember: Bool = true) {
        defer {
            queueSearchLink = state.queueSearchLink
            inferredFromStatus = track != nil && state.activeID == nil && !anyPlaybackDevice
        }
        if remember { lastState = state }
        lastYnisonStateSummary = "Профиль: \(useMobileYnisonProfile ? "mobile" : "web") · Устройства: \(state.devices.count) · активное: \(state.activeID == nil ? "нет" : (state.activeDeviceKnown ? "есть" : "не в списке")) · очередь: \(state.queueItemCount) · трек: \(state.track == nil ? "нет" : "есть") · позиция: \(state.anchor == nil ? "нет" : "есть")"
        let phones = state.devices.filter { $0.isIOS && $0.canBePlayer != false }
        knownIOSCount = phones.count
        devices = phones.filter(\.isOnline)
        let chosenID = state.playbackSourceID(preferred: preferredPhone.nonEmpty,
                                             nowMS: Int(Date().timeIntervalSince1970 * 1000),
                                             anyDevice: anyPlaybackDevice)
        let age = state.statusAgeMS.map { String($0 / 1000) + " с" } ?? "—"
        let position = state.anchor.map { String($0.positionMS / 1000) + "/" + String($0.durationMS / 1000) + " с" } ?? "—"
        let paused = state.anchor.map { $0.isPaused ? "пауза" : "играет" } ?? "—"
        let source = ["iOS": "iOS", "other": "другое", "unknown": "не в списке", "missing": "нет", "server-disconnect": "сервер отключил активное устройство"][state.statusSource] ?? "—"
        lastYnisonStateSummary += "\nАвтор статуса: \(source) · возраст: \(age) · \(position) · \(paused) · источник: \(chosenID == nil ? "не подтверждён" : (anyPlaybackDevice ? "любое устройство" : (state.activeID == nil ? "по статусу" : "активный")))"
        let queueAge = state.queueAgeMS.map { String($0 / 1000) + " с" } ?? "—"
        let reason = state.phoneRejectionReason(preferred: preferredPhone.nonEmpty,
                                               nowMS: Int(Date().timeIntervalSince1970 * 1000))
        lastYnisonStateSummary += "\nАвтор очереди: \(state.queueSource) · возраст: \(queueAge) · отказ iPhone: \(reason)"
        if let candidate = state.track, !candidate.title.isEmpty {
            lastYnisonStateSummary += "\nТрек в очереди: \(Self.bounded(candidate.title))"
        }
        let effectiveAnchor = accountPlaybackTracker.resolve(state)
        let confidence = accountPlaybackTracker.confidence
        ynisonLog.record(state, chosenID: chosenID, effective: effectiveAnchor, confidence: confidence)
        lastYnisonStateSummary += "\nСтатус: \(confidence.rawValue) · версия есть: \(state.statusVersion != nil ? "да" : "нет") · метка статуса есть: \(state.statusTimestampMS.map { $0 > 0 } == true ? "да" : "нет")"
        guard let chosenID else {
            clearTrack(discardImport: false, resetTracker: false)
            if anyPlaybackDevice {
                remoteStatus = "Нет данных о воспроизведении"
            } else if state.activeID != nil {
                remoteStatus = "Сейчас играет другое устройство"
            } else if devices.isEmpty {
                remoteStatus = phones.isEmpty ? "Яндекс Музыка пока не видит iPhone" : "Яндекс Музыка показывает iPhone офлайн"
            } else if devices.count > 1 && preferredPhone.isEmpty {
                remoteStatus = "Выберите iPhone в настройках"
            } else {
                remoteStatus = "Включите песню в Яндекс Музыке"
            }
            return
        }
        guard let nextTrack = state.track, let anchor = effectiveAnchor else {
            clearTrack(discardImport: false, resetTracker: false)
            remoteStatus = anyPlaybackDevice ? "Нет данных о воспроизведении" : "Включите песню на iPhone"
            return
        }
        if state.anchor?.isPaused == true && !anchor.isPaused {
            lastYnisonStateSummary += "\nВоспроизведение оценено по событиям позиции"
        }
        if track?.id == nextTrack.id, activeSourceID == chosenID, let previous = remoteAnchor {
            guard anchor.observedAt >= previous.observedAt else { return }
            syncMetrics.recordCorrection(previous: previous, received: anchor)
        }
        if track?.id != nextTrack.id || activeSourceID != chosenID {
            recordingRevision = UUID()
            clearOnlineData()
            if importedTrackID != nextTrack.id {
                discardLyrics()
                do {
                    if let saved = try library.load(trackID: nextTrack.id) {
                        importedTrackID = nextTrack.id
                        importedLines = saved.lines
                        importedText = saved.text
                        offsetMS = saved.offsetMS
                    }
                } catch {
                    libraryMessage = "Не удалось открыть сохранённый текст. Загрузите его ещё раз."
                }
            }
        }
        activeSourceID = chosenID
        track = nextTrack
        remoteAnchor = anchor
        motionProbe.recordRemoteFrame()
        if confidence == .unknown {
            remoteStatus = "Состояние воспроизведения не подтверждено"
        } else if confidence == .inferred {
            remoteStatus = anchor.isPaused ? "Пауза · оценка по событиям" : "Играет · оценка по событиям"
        } else if anyPlaybackDevice {
            remoteStatus = anchor.isPaused ? "Пауза · по данным Яндекс Музыки" : "Играет · любое устройство"
        } else if state.activeID == nil {
            remoteStatus = anchor.isPaused ? "Пауза · по данным Яндекс Музыки" : "Играет · по данным Яндекс Музыки"
        } else {
            remoteStatus = anchor.isPaused ? "Пауза на iPhone" : "Играет на iPhone"
        }
    }

    private func clearTrack(discardImport: Bool = true, resetTracker: Bool = true) {
        if track != nil || activeSourceID != nil { recordingRevision = UUID() }
        track = nil
        queueSearchLink = nil
        inferredFromStatus = false
        remoteAnchor = nil
        if resetTracker { accountPlaybackTracker.reset() }
        clearOnlineData()
        activeSourceID = nil
        if discardImport { discardLyrics() }
    }

    private func clearOnlineData() {
        artist = ""
        remoteTrack = nil
        onlineLines = []
        searchStatus = ""
        if importedTrackID == nil { offsetMS = 0 }
    }

    private func discardLyrics() {
        libraryMessage = ""
        importedText = ""
        importedTrackID = nil
        importedLines = []
        offsetMS = 0
    }

    private func resetRemote() {
        connectionID = UUID()
        lastState = nil
        preferredPhone = ""
        devices = []
        knownIOSCount = 0
        lastYnisonStateSummary = ""
        lastYnisonDiagnostic = nil
        terminal = false
        waitingForUnlock = false
        syncMetrics = SyncRecoveryMetrics()
        clearTrack()
        remoteStatus = hasToken ? "Подключаемся…" : "Подключите Яндекс Музыку"
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
