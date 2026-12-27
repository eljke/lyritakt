import PlaybackCore
import SwiftUI

@MainActor
struct RecordingSearch: View {
    @Environment(\.dismiss) private var dismiss
    let model: PlayerModel
    @State private var byLink = true
    @State private var link: String
    private let initialLink: String
    @State private var title = ""
    @State private var artist = ""
    @State private var album = ""
    @State private var duration = ""
    @State private var busy: Bool
    @State private var message = ""

    init(model: PlayerModel, initialLink: String = "", autoSubmit: Bool = false) {
        _busy = State(initialValue: autoSubmit)
        self.model = model
        self.initialLink = initialLink
        _link = State(initialValue: initialLink)
    }

    private var manual: Recording? {
        let parts = duration.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let minutes = Int(parts[0]), (0...1439).contains(minutes),
              let seconds = Int(parts[1]), (0...59).contains(seconds) else { return nil }
        let song = Recording(title: title, artist: artist, album: album, durationMS: (minutes * 60 + seconds) * 1000)
        return song.request == nil ? nil : song
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Способ", selection: $byLink) {
                        Text("Ссылка").tag(true)
                        Text("По названию").tag(false)
                    }
                    .pickerStyle(.segmented)
                    if byLink {
                        TextField("https://music.yandex.ru/…", text: $link)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !link.isEmpty && Recording.trackID(from: link) == nil {
                            Text("Нужна полная ссылка на песню. Можно найти её по названию.").font(.footnote)
                        }
                        Text(!initialLink.isEmpty && link == initialLink
                            ? "В Яндекс отправится только номер песни."
                            : "Скопируйте ссылку через «Поделиться» в Яндекс Музыке. В Яндекс отправится только номер песни.")
                            .font(.footnote)
                    } else {
                        TextField("Название песни", text: $title)
                        TextField("Исполнитель", text: $artist)
                        TextField("Альбом", text: $album)
                        TextField("Длительность, например 3:45", text: $duration)
                            .keyboardType(.numbersAndPunctuation)
                    }
                }
                .disabled(busy)
                Section {
                    Button("Найти текст") { busy = true }
                        .accessibilityIdentifier("search.submit")
                        .disabled(busy || (byLink ? Recording.trackID(from: link) == nil : manual == nil))
                    if busy { ProgressView("Ищем текст…") }
                    if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
                } footer: {
                    Text("LRCLIB получит название песни, исполнителя, альбом и длительность. Используйте тексты, на которые у вас есть права.")
                }
            }
            .navigationTitle("Поиск песни")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .task(id: busy) {
                guard busy else { return }
                defer { busy = false }
                message = ""
                do {
                    let result: CatalogTrack
                    if byLink, let id = Recording.trackID(from: link) {
                        result = try await model.catalog.track(id: id)
                    } else if !byLink, let manual {
                        result = CatalogTrack(recording: manual, cover: nil)
                    } else { return }
                    try Task.checkCancellation()
                    let lines = try await model.catalog.lines(for: result.recording)
                    try Task.checkCancellation()
                    model.openSong(result, lines: lines)
                    dismiss()
                } catch {
                    message = (error as? TrackCatalog.Failure)?.errorDescription ?? "Не удалось выполнить поиск. Проверьте подключение."
                }
            }
        }
    }
}
