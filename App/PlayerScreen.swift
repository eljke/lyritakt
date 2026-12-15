import ActivityKit
import PlaybackCore
import SwiftUI
import UniformTypeIdentifiers
import UIKit

@MainActor
struct PlayerScreen: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = PlayerModel()
    @State private var activity = ActivityCard()
    @State private var cardEnabled = false
    @State private var showSettings = false
    @State private var showSearch = false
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
                VStack(alignment: .leading, spacing: 22) {
                    Picker("Источник", selection: $model.mode) {
                        ForEach(PlayerModel.Mode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    if PlayerActivity.labLyricsEnabled {
                        LabActivityInspector(enabled: $cardEnabled)
                    }

                    if !showKaraoke {
                        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                            playback(at: model.clock.now)
                        }
                    }

                    if model.mode == .demo, model.hasPreview {
                        Text(model.lyricsLabel).font(.footnote.weight(.medium))
                    }
                    if model.mode == .ynison {
                        sourceActions
                        NavigationLink {
                            ParkedVideoScreen(model: model)
                        } label: {
                            Label("Видео на стоянке", systemImage: "airplayvideo")
                        }
                        if model.track != nil {
                            Text(model.lyricsLabel).font(.footnote.weight(.medium))
                        }
                    } else {
                        Button("Найти текст", systemImage: "magnifyingglass") { showSearch = true }
                            .buttonStyle(.borderedProminent)
                        HStack {
                            Button("Свой LRC", systemImage: "doc.text") { showPreview = true }
                            Spacer()
                            if model.hasPreview {
                                Button("Вернуть демо") { model.closePreview() }
                            }
                        }
                    }
                }
                .padding()
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background {
                ZStack {
                    Color(uiColor: .systemBackground)
                    LinearGradient(colors: [model.palette.background.color.opacity(colorScheme == .dark ? 1 : 0.1), .clear],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                .ignoresSafeArea()
            }
            .navigationTitle("LyriTakt")
            .toolbar {
                Button("Караоке", systemImage: "music.mic") {
                    showKaraoke = true
                }
                .accessibilityIdentifier("karaoke.open")
                Button("Настройки", systemImage: "gearshape") {
                    showSettings = true
                }
            }
        }
        .fullScreenCover(isPresented: $showKaraoke) {
            KaraokePreviewScreen(model: model)
        }
        .sheet(isPresented: $showSearch) {
            RecordingSearch(model: model)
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
            } catch PlayerModel.ImportFailure.changedTrack {
                errorText = "Трек успел смениться. Выберите LRC для текущего трека"
            } catch PlayerModel.ImportFailure.noTimestamps {
                errorText = "В файле нет строк с временными метками"
            } catch {
                errorText = "Откройте LRC в UTF-8 размером до 512 КБ"
            }
        }
        .alert("Не удалось выполнить действие", isPresented: Binding(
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
                else if model.mode == .demo {
                    _ = try? await activity.publish(model.activityState(forceStale: false), start: false)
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
                    if !running && (model.mode == .demo || !model.motionProbe.canObserveInBackground) { return }
                    let validity = model.activityValidity(inBackground: !running)
                    let submitted = try await activity.publish(
                        model.activityState(forceStale: !running && validity <= .zero),
                        start: start && running,
                        validFor: validity)
                    if submitted { model.motionProbe.recordActivitySubmission() }
                    start = false
                    try await Task.sleep(for: .milliseconds(PlayerActivity.labLyricsEnabled ? 250 : (running ? 1000 : 2000)))
                } catch is CancellationError {
                    return
                } catch {
                    errorText = "Не удалось обновить Live Activity. Проверьте разрешение на эфиры."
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
                                      at: time, freshness: model.mode == .demo ? .seconds(86_400) : .seconds(45))
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Group {
                    if let image = model.artwork?.image {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        ZStack {
                            LinearGradient(colors: [Color.indigo, Color.purple, Color.orange],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                            Image(systemName: "waveform").font(.largeTitle).foregroundStyle(.white)
                        }
                    }
                }
                .frame(width: 76, height: 76)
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
                        Label(stale ? "Данные устарели" : model.remoteStatus, systemImage: stale ? "clock" : "iphone")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let anchor = model.anchor, !stale {
                if model.mode == .demo {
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
                } else {
                    ProgressView(value: Double(position), total: Double(anchor.durationMS))
                        .accessibilityLabel("Позиция воспроизведения")
                }
                if frame.phase == .finished {
                    Text("Трек завершён").foregroundStyle(.secondary)
                } else if frame.phase != .disconnected && frame.phase != .noLyrics {
                    lyricCard(index: frame.index)
                }
                if model.mode == .demo && model.hasPreview {
                    Text("Запустите таймер вместе с треком. Ползунком можно подстроить позицию.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
                Text(index == nil ? "До первой строки" : "Инструментальный фрагмент")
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
        .frame(maxWidth: .infinity, minHeight: 140, alignment: .leading)
        .clipped()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: index)
        .padding(22)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
    }

    @ViewBuilder
    private var sourceActions: some View {
        if let track = model.track {
            Button(model.importedTrackID == track.id ? "Заменить LRC" : "Открыть LRC для этого трека", systemImage: "doc.badge.plus") {
                importTrackID = track.id
                showImporter = true
            }
            .buttonStyle(.borderedProminent)
            if !model.searchStatus.isEmpty {
                Text(model.searchStatus).font(.footnote)
            }
            if !model.libraryMessage.isEmpty {
                Text(model.libraryMessage).font(.footnote)
            }
            if model.importedTrackID != track.id && !model.hasOnlineLyrics {
                Text("Выберите LRC именно для этой записи. Текст и поправка сохранятся на iPhone для следующих прослушиваний.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Stepper(value: Binding(get: { model.offsetMS }, set: { model.setOffset($0) }), in: -5000...5000, step: 250) {
                    Text("Поправка \(Double(model.offsetMS) / 1000, format: .number.precision(.fractionLength(2))) с")
                }
                if model.offsetMS != 0 {
                    Button("Сбросить поправку") { model.setOffset(0) }
                }
            }
        } else if model.hasToken {
            Button("Подключиться заново", systemImage: "arrow.clockwise") { model.reconnect() }
            if model.devices.count > 1 {
                Button("Выбрать iPhone", systemImage: "iphone") { showSettings = true }
            }
        } else {
            Button("Настроить подключение", systemImage: "person.crop.circle") { showSettings = true }
                .buttonStyle(.borderedProminent)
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
                Section("Доступ к Яндекс Музыке") {
                    if model.hasToken {
                        Text(model.remoteStatus)
                        Button("Переподключиться") { model.reconnect(); dismiss() }
                        Button("Удалить токен", role: .destructive) {
                            do {
                                try model.logout()
                                cardEnabled = false
                                message = ""
                            } catch {
                                message = "Не удалось удалить токен из Связки ключей"
                            }
                        }
                    } else {
                        SecureField("OAuth-токен", text: $token)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .privacySensitive()
                        Button("Сохранить токен") {
                            do {
                                try model.saveToken(token)
                                token = ""
                                dismiss()
                            } catch TokenVault.Failure.invalidToken {
                                message = "Проверьте формат токена"
                            } catch {
                                message = "Не удалось сохранить токен в Связке ключей"
                            }
                        }
                        .disabled(token.isEmpty)
                        Text("Вход в Яндекс Музыку на iPhone не передаёт сюда токен. Для автоматической синхронизации нужен разрешённый доступ к Ynison. Без токена используйте «Демо → Найти текст».")
                            .font(.footnote)
                    }
                    if !message.isEmpty { Text(message).foregroundStyle(.red) }
                }
                if !model.devices.isEmpty {
                    Section("Устройство воспроизведения") {
                        Picker("iPhone", selection: Binding(get: { model.preferredPhone }, set: { model.choosePhone($0) })) {
                            Text("Авто при одном iOS-устройстве").tag("")
                            ForEach(model.devices) { device in
                                Text(device.title.isEmpty ? "iOS-устройство \(device.id.suffix(4))" : device.title).tag(device.id)
                            }
                            if !model.preferredPhone.isEmpty && !model.devices.contains(where: { $0.id == model.preferredPhone }) {
                                Text("Выбранное устройство недоступно").tag(model.preferredPhone)
                            }
                        }
                    }
                }
                Section("Автопоиск текстов") {
                    if !model.originalLyrics.available {
                        Text("Оригинальные тексты Яндекс Музыки недоступны. Подключение Ynison даёт позицию трека.")
                            .font(.footnote)
                    }
                    Toggle("Искать в LRCLIB", isOn: Binding(get: { model.autoSearch }, set: { model.autoSearch = $0 }))
                    Text("До отключения или выхода из аккаунта передавать в LRCLIB исполнителя, трек, альбом и длительность при смене записи. Локальный LRC имеет приоритет. Используйте тексты, на просмотр которых у вас есть права.")
                        .font(.footnote)
                }
                Section("Библиотека LRC") {
                    Text("Привязанные к трекам файлы остаются на iPhone после выхода из аккаунта.")
                        .font(.footnote)
                    Button("Очистить библиотеку", role: .destructive) { confirmErase = true }
                        .confirmationDialog("Удалить все сохранённые тексты и поправки?", isPresented: $confirmErase) {
                            Button("Удалить всё", role: .destructive) {
                                do { try model.eraseLibrary() }
                                catch { message = "Не удалось очистить библиотеку" }
                            }
                            Button("Отмена", role: .cancel) {}
                        }
                }
                Section("Карточка CarPlay") {
                    if PlayerActivity.labLyricsEnabled {
                        Toggle("Тест текста: симулятор", isOn: $cardEnabled)
                        Text("Лабораторный режим симулятора. Сеанс до 2 минут; при уходе приложения в фон выключается. На физическом устройстве текст в Live Activity отключён до проверки безопасного режима парковки.")
                            .font(.footnote)
                    } else {
                        Toggle("Включить Live Activity", isOn: $cardEnabled)
                        Text("В «Демо» таймер продолжает отсчёт по времени iPhone. Для Яндекс Музыки показано последнее состояние плеера до истечения срока актуальности.")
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
