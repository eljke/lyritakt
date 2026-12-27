import ActivityKit
import PlaybackCore
import SwiftUI
import UniformTypeIdentifiers
import UIKit

@MainActor
struct PlayerScreen: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    private var wide: Bool { verticalSizeClass == .compact && !typeSize.isAccessibilitySize }
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = PlayerModel()
    @State private var activity = ActivityCard()
    @State private var cardEnabled = false
    @State private var showSettings = false
    private struct SearchRequest: Identifiable {
        let id = UUID()
        let link: String
        var autoSubmit = false
    }

    private var pendingSong: String? {
        guard searchRequest == nil, !showKaraoke, !showSettings, !showPreview, !showImporter else { return nil }
        return SharedSongInbox.shared.link
    }

    @State private var searchRequest: SearchRequest?
    @State private var showPreview = false
    @State private var showKaraoke = false
    @State private var showImporter = false
    @State private var importTrackID: String?
    @State private var errorText: String?

    private var running: Bool { scenePhase != .background }
    private var observing: Bool { running || model.motionProbe.canObserveInBackground }
    private var connection: UUID? { observing && model.mode == .ynison && model.hasToken ? model.connectionID : nil }
    private var artistRequest: RecordingRequest? {
        guard running, let connection, let track = model.track else { return nil }
        return RecordingRequest(session: connection, revision: model.recordingRevision,
                                trackID: track.id, consent: model.autoSearch)
    }
    private var cardRunning: Bool {
        PlayerActivity.labLyricsEnabled ? scenePhase == .active : observing
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: wide ? 14 : 22) {
                    Picker("Источник", selection: $model.mode) {
                        ForEach(PlayerModel.Mode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Источник песни")

                    #if targetEnvironment(simulator)
                    if ProcessInfo.processInfo.arguments.contains("--activity-inspector") {
                        LabActivityInspector(enabled: $cardEnabled)
                    }
                    #endif

                    if model.hasSong {
                        if !showKaraoke {
                            TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                                playback(at: model.clock.now)
                            }
                        }
                        if !model.lines.isEmpty {
                            NavigationLink {
                                ParkedVideoScreen(model: model)
                            } label: {
                                Label("Текст на внешнем экране", systemImage: "airplayvideo")
                            }
                            .buttonStyle(.bordered)
                        }
                    } else {
                        welcome
                    }
                    if model.mode == .ynison { sourceActions }
                    if model.mode == .manual { manualActions }
                }
                .padding()
                .frame(maxWidth: wide ? 860 : 620)
                .frame(maxWidth: .infinity)
            }
            .background {
                ZStack {
                    Color(uiColor: .systemBackground)
                    if model.hasSong {
                        LinearGradient(colors: [model.palette.background.color.opacity(colorScheme == .dark ? 1 : 0.1), .clear],
                                       startPoint: .top, endPoint: .bottom)
                    }
                }
                .ignoresSafeArea()
            }
            .navigationTitle("LyriTakt")
            .toolbar {
                if !model.lines.isEmpty {
                    Button("Караоке", systemImage: "music.mic") {
                        showKaraoke = true
                    }
                    .accessibilityIdentifier("karaoke.open")
                }
                Button("Настройки", systemImage: "gearshape") {
                    showSettings = true
                }
            }
        }
        .fullScreenCover(isPresented: $showKaraoke) {
            KaraokePreviewScreen(model: model)
        }
        .onChange(of: pendingSong, initial: true) { _, link in
            guard let link else { return }
            SharedSongInbox.shared.link = nil
            searchRequest = SearchRequest(link: link, autoSubmit: model.autoSearch)
        }
        .sheet(item: $searchRequest) { request in
            RecordingSearch(model: model, initialLink: request.link, autoSubmit: request.autoSubmit)
        }
        .sheet(isPresented: $showPreview) {
            PreviewEditor(model: model)
        }
        .sheet(isPresented: $showSettings) {
            SettingsScreen(model: model, cardEnabled: $cardEnabled)
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data, .plainText]) { result in
            guard let importTrackID else { return }
            defer { self.importTrackID = nil }
            do {
                try model.importLyrics(from: result.get(), for: importTrackID)
            } catch CocoaError.userCancelled {
                return
            } catch PlayerModel.ImportFailure.changedTrack {
                errorText = "Песня сменилась. Выберите файл заново."
            } catch PlayerModel.ImportFailure.noTimestamps {
                errorText = "Укажите время начала каждой строки."
            } catch {
                errorText = "Не удалось прочитать файл. Выберите текст до 512 КБ."
            }
        }
        .alert("LyriTakt", isPresented: Binding(
            get: { errorText != nil }, set: { if !$0 { errorText = nil } }
        )) {
            Button("Закрыть", role: .cancel) { errorText = nil }
        } message: {
            Text(errorText ?? "")
        }
        .onChange(of: observing) { _, isObserving in
            if !isObserving { model.suspend() }
        }
        .onChange(of: scenePhase) { _, phase in
            model.logContext("scene phase=\(String(describing: phase))")
            model.motionProbe.expireIfNeeded()
            if phase == .active { model.resumeAfterUnlock() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            model.resumeAfterUnlock()
        }
        .onChange(of: model.mode) { _, _ in model.motionProbe.stop(reason: "Источник изменён") }
        .onChange(of: model.hasToken) { _, available in
            if !available { model.motionProbe.stop(reason: "Доступ к Ynison отключён") }
        }
        #if targetEnvironment(simulator)
        .task {
            guard ProcessInfo.processInfo.arguments.contains("--ui-shared-song") else { return }
            model.autoSearch = false
            var intent = SharedSongIntent()
            intent.input = "Песня https://music.yandex.ru/album/11/track/42?utm_source=share"
            _ = try? await intent.perform()
        }
        .task(id: scenePhase) {
            guard scenePhase == .active, ProcessInfo.processInfo.arguments.contains("--carplay-demo") else { return }
            model.setDemo(position: 0, paused: false)
            cardEnabled = true
            for _ in 0..<4 {
                do { try await Task.sleep(for: .seconds(23)) }
                catch { return }
                guard cardEnabled else { return }
                model.setDemo(position: 0, paused: false)
            }
        }
        #endif
        .task(id: model.cover) { await model.loadArtwork() }
        .task(id: connection) {
            if connection != nil { await model.observe() }
        }
        .task(id: artistRequest) { [artistRequest] in
            if let artistRequest { await model.loadRecording(for: artistRequest) }
        }
        .onChange(of: cardRunning) { _, active in
            if PlayerActivity.labLyricsEnabled && !active { cardEnabled = false }
        }
        .task(id: [cardEnabled, cardRunning]) {
            guard cardEnabled else { await activity.stop(); return }
            guard cardRunning else {
                if PlayerActivity.labLyricsEnabled { await activity.stop() }
                else if model.usesTimer {
                    _ = try? await activity.publish(model.activityState(forceStale: false), start: false)
                } else {
                    let paused = PlayerActivity.ContentState(title: "", artist: "",
                                                             playback: .disconnected, updatesPaused: true)
                    _ = try? await activity.publish(paused, start: false)
                }
                return
            }
            let deadline = model.clock.now.advanced(by: .seconds(120))
            var start = true
            while !Task.isCancelled {
                if PlayerActivity.labLyricsEnabled && model.clock.now >= deadline {
                    cardEnabled = false
                    return
                }
                do {
                    model.motionProbe.expireIfNeeded()
                    if !running && (model.usesTimer || !model.motionProbe.canObserveInBackground) { return }
                    let validity = model.activityValidity(inBackground: !running)
                    let submitted = try await activity.publish(
                        model.activityState(forceStale: !running && validity <= .zero),
                        start: start && running,
                        validFor: validity)
                    if submitted {
                        model.motionProbe.recordActivitySubmission()
                        start = false
                    }
                    try await Task.sleep(for: .milliseconds(PlayerActivity.labLyricsEnabled ? 250 : (running ? 1000 : 2000)))
                } catch is CancellationError {
                    return
                } catch {
                    errorText = "Разрешите эфиры в настройках iPhone."
                    cardEnabled = false
                    return
                }
            }
        }
    }

    private func playback(at time: ContinuousClock.Instant) -> some View {
        let position = model.position(at: time)
        let stale = model.mode == .ynison && (!running || model.remoteAnchor?.isStale(at: time) == true)
        let frame = KaraokeFrame.make(lines: model.lines, anchor: model.anchor, offsetMS: model.offsetMS,
                                      at: time, freshness: model.usesTimer ? .seconds(86_400) : .seconds(45))
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
                          : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
        return layout {
            VStack(alignment: .leading, spacing: wide ? 6 : 14) {
                HStack(spacing: 16) {
                    Group {
                        if let image = model.artwork?.image {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else {
                            ZStack {
                                model.palette.background.color
                                Image(systemName: "waveform").font(.largeTitle).foregroundStyle(.white)
                            }
                        }
                    }
                    .frame(width: wide ? 52 : 76, height: wide ? 52 : 76)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.title)
                            .font(.title2.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        if !model.byline.isEmpty {
                            Text(model.byline).foregroundStyle(.secondary)
                        }
                        if model.mode == .ynison {
                            Label(stale ? "Обновляем песню…" : model.remoteStatus, systemImage: stale ? "clock" : "iphone")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let anchor = model.anchor, !stale {
                    if model.usesTimer {
                        Slider(value: Binding(
                            get: { Double(position) },
                            set: { model.setDemo(position: Int($0), paused: anchor.isPaused) }
                        ), in: 0...Double(anchor.durationMS))
                        .accessibilityLabel("Позиция таймера")
                        Text(Duration.milliseconds(position).formatted(.time(pattern: .minuteSecond)))
                            .monospacedDigit()
                            .font(.caption)
                        ViewThatFits(in: .horizontal) {
                            HStack { demoControls(position: position, paused: anchor.isPaused) }
                            VStack(alignment: .leading) { demoControls(position: position, paused: anchor.isPaused) }
                        }
                        .buttonStyle(.bordered)
                        LineSyncButton(model: model)
                    } else {
                        ProgressView(value: Double(position), total: Double(anchor.durationMS))
                            .accessibilityLabel("Позиция воспроизведения")
                    }
                    if !model.lines.isEmpty && (model.mode == .ynison || model.lyricsLabel == "LRCLIB") {
                        Text(model.lyricsLabel).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !stale {
                if frame.phase == .finished {
                    Text("Песня закончилась").foregroundStyle(.secondary)
                } else if frame.phase != .disconnected && frame.phase != .noLyrics {
                    lyricCard(index: frame.index)
                }
            }
        }
    }

    @ViewBuilder
    private func demoControls(position: Int, paused: Bool) -> some View {
        let ended = position >= model.demoAnchor.durationMS
        Button(ended ? "Повторить" : (paused ? "Продолжить" : "Пауза"), systemImage: paused || ended ? "play.fill" : "pause.fill") {
            model.setDemo(position: ended ? 0 : position, paused: ended ? false : !paused)
        }
        Button("С начала", systemImage: "arrow.counterclockwise") {
            model.setDemo(position: 0, paused: false)
        }
    }

    private func lyricCard(index: Int?) -> some View {
        let lines = model.lines
        let upcoming = index.map { $0 + 1 } ?? 0
        return VStack(alignment: .leading, spacing: 13) {
            if let index, index > 0, !lines[index - 1].text.isEmpty {
                Text(lines[index - 1].text)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            if let index, !lines[index].text.isEmpty {
                Text(lines[index].text)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(colorScheme == .dark ? model.palette.highlight.color : Color.primary)
                    .accessibilityLabel("Текущая строка. \(lines[index].text)")
            } else {
                Text(index == nil ? "Вступление" : "Проигрыш")
                    .foregroundStyle(.secondary)
            }
            if lines.indices.contains(upcoming), !lines[upcoming].text.isEmpty {
                Text(lines[upcoming].text)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Следующая строка. \(lines[upcoming].text)")
            }
        }
        .id(index)
        .transition(reduceMotion ? .identity : .asymmetric(
            insertion: .move(edge: .bottom).combined(with: .opacity),
            removal: .move(edge: .top).combined(with: .opacity)
        ))
        .frame(maxWidth: .infinity, minHeight: wide ? 108 : 140, alignment: .leading)
        .clipped()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: index)
        .padding(22)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
    }

    private var welcome: some View {
        VStack(spacing: 12) {
            if model.mode == .manual {
                Image(systemName: "text.quote").font(.largeTitle).foregroundStyle(.secondary)
                Text("Текст песни").font(.title2.bold())
                Text("Вставьте ссылку на песню или найдите её по названию. Таймер вы запускаете сами.")
                    .foregroundStyle(.secondary)
            } else if model.hasToken {
                Image(systemName: "iphone").font(.largeTitle).foregroundStyle(.secondary)
                Text(model.remoteStatus).font(.headline)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = model.retryRemaining(at: context.date)
                    if remaining > 0 {
                        Text("Повтор через \(remaining / 60) мин \(remaining % 60) с")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            } else {
                Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.secondary)
                Text("Подключите Яндекс Музыку").font(.title2.bold())
                Text("Текст будет следовать за песней на iPhone. Для подключения нужен отдельный ключ доступа.")
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.top, 24)
        .frame(maxWidth: .infinity)
    }

    private var manualActions: some View {
        VStack(spacing: 14) {
            Button("Найти текст", systemImage: "magnifyingglass") { searchRequest = SearchRequest(link: "") }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            Button("Загрузить текст", systemImage: "doc.badge.plus") { showPreview = true }
            if model.hasPreview {
                Button("Закрыть песню") { model.closePreview() }
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var sourceActions: some View {
        if let track = model.track {
            if model.lines.isEmpty {
                if !model.autoSearch {
                    SearchConsent(model: model)
                } else if model.searchStatus.isEmpty || model.searchStatus == "Ищем текст…" {
                    ProgressView("Ищем текст…")
                } else {
                    Text(model.searchStatus).foregroundStyle(.secondary)
                    Button("Повторить поиск") { model.retryLyrics() }
                }
            } else {
                if !model.lyricsDurationWarning.isEmpty {
                    Text(model.lyricsDurationWarning).font(.footnote).foregroundStyle(.secondary)
                }
                Stepper(value: Binding(get: { model.offsetMS }, set: { model.setOffset($0) }), in: -5000...5000, step: 250) {
                    Text("Сдвиг текста \(Double(model.offsetMS) / 1000, format: .number.precision(.fractionLength(2))) с")
                }
                if model.offsetMS != 0 {
                    Button("Сбросить сдвиг") { model.setOffset(0) }
                }
            }
            Button(model.importedTrackID == track.id ? "Заменить текст" : "Загрузить текст", systemImage: "doc.badge.plus") {
                importTrackID = track.id
                showImporter = true
            }
            if !model.libraryMessage.isEmpty { Text(model.libraryMessage).font(.footnote) }
        } else {
            VStack(spacing: 14) {
                if model.hasToken {
                    Button("Подключиться снова") { model.reconnect() }
                    if !model.anyPlaybackDevice && !model.devices.isEmpty {
                        Button("Выбрать iPhone") { showSettings = true }
                    }
                    if let link = model.queueSearchLink {
                        Button("Песня из очереди") {
                            searchRequest = SearchRequest(link: link)
                        }
                        .buttonStyle(.borderedProminent)
                        Text("В очереди может быть предыдущая песня. Таймер нужно запустить вручную.")
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    } else {
                        Button("Найти текст вручную") { searchRequest = SearchRequest(link: "") }
                    }
                } else {
                    Button("Подключить") { showSettings = true }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    Button("Найти текст вручную") { model.mode = .manual; searchRequest = SearchRequest(link: "") }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

}

private struct SearchConsent: View {
    @Bindable var model: PlayerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Искать текст автоматически", isOn: $model.autoSearch)
            Text("LRCLIB получит название песни, исполнителя, альбом и длительность. Поиск работает до отключения или выхода из аккаунта.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

@MainActor
private struct SettingsScreen: View {
    @Environment(\.dismiss) private var dismiss
    let model: PlayerModel
    @Binding var cardEnabled: Bool
    @State private var confirmErase = false
    @State private var token = ""
    @State private var message = ""

    var body: some View {
        NavigationStack {
            Form {
                NavigationLink("Диагностика") { DiagnosticsScreen(model: model) }
                Section("Яндекс Музыка") {
                    if model.hasToken {
                        Text(model.remoteStatus)
                        Button("Подключиться снова") { model.reconnect(); dismiss() }
                        Button("Выйти", role: .destructive) {
                            do {
                                try model.logout()
                                cardEnabled = false
                                message = ""
                            } catch {
                                message = "Не удалось удалить ключ из Связки ключей"
                            }
                        }
                    } else {
                        SecureField("Ключ доступа", text: $token)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .privacySensitive()
                        Button("Подключить") {
                            do {
                                try model.saveToken(token)
                                token = ""
                                dismiss()
                            } catch TokenVault.Failure.invalidToken {
                                message = "Проверьте формат ключа"
                            } catch {
                                message = "Не удалось сохранить ключ в Связке ключей"
                            }
                        }
                        .disabled(token.isEmpty)
                        Text("Вход в Яндекс Музыку не даёт доступ автоматически. Если у вас нет ключа, выберите «Вручную». Ключ хранится в Связке ключей iPhone.")
                            .font(.footnote)
                    }
                    if !message.isEmpty { Text(message).foregroundStyle(.red) }
                }
                Section("Устройство воспроизведения") {
                    Toggle("Любое устройство", isOn: Binding(get: { model.anyPlaybackDevice }, set: { model.anyPlaybackDevice = $0 }))
                        .accessibilityIdentifier("ynison.anyPlaybackDevice")
                    Toggle("Мобильное подключение (эксперимент)", isOn: Binding(get: { model.useMobileYnisonProfile }, set: { model.useMobileYnisonProfile = $0 }))
                    Text("«Любое устройство» учитывает и другие плееры аккаунта. Может появиться предыдущая песня. Мобильное подключение использует профиль Android.")
                        .font(.footnote)
                    if !model.anyPlaybackDevice && !model.devices.isEmpty {
                        Picker("iPhone", selection: Binding(get: { model.preferredPhone }, set: { model.choosePhone($0) })) {
                            Text("Автоматически").tag("")
                            ForEach(model.devices) { device in
                                Text(device.title.isEmpty ? "iOS-устройство \(device.id.suffix(4))" : device.title).tag(device.id)
                            }
                            if !model.preferredPhone.isEmpty && !model.devices.contains(where: { $0.id == model.preferredPhone }) {
                                Text("Выбранное устройство недоступно").tag(model.preferredPhone)
                            }
                        }
                    }
                }
                Section("Тексты") {
                    SearchConsent(model: model)
                    Text("Тексты из Яндекс Музыки пока недоступны. Загруженные вами тексты используются в первую очередь.")
                        .font(.footnote)
                }
                Section("Мои тексты") {
                    Text("Привязанные к трекам файлы остаются на iPhone после выхода из аккаунта.")
                        .font(.footnote)
                    Button("Очистить библиотеку", role: .destructive) { confirmErase = true }
                        .confirmationDialog("Удалить все тексты и настройки сдвига?", isPresented: $confirmErase) {
                            Button("Удалить всё", role: .destructive) {
                                do { try model.eraseLibrary() }
                                catch { message = "Не удалось очистить библиотеку" }
                            }
                            Button("Отмена", role: .cancel) {}
                        }
                }
                Section("Эфиры") {
                    if PlayerActivity.labLyricsEnabled && ProcessInfo.processInfo.arguments.contains("--activity-inspector") {
                        Toggle("Тест текста: симулятор", isOn: $cardEnabled)
                        Text("Текст доступен только в симуляторе до двух минут и пока приложение открыто.")
                            .font(.footnote)
                    } else {
                        Toggle("Показывать на экране блокировки", isOn: $cardEnabled)
                        Text("В CarPlay видны данные песни без текста. В фоне информация о песне может перестать обновляться.")
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("Настройки")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }
}
