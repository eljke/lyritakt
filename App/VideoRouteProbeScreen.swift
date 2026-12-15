import AVFoundation
import AVKit
import CoreVideo
import SwiftUI

// A short, genuine video with no audio track and no song data.
// This diagnoses the system's supported output routes; it is not karaoke.
struct VideoRouteProbeScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var player: AVPlayer?
    @State private var movieURL: URL?
    @State private var message = "Готовим тестовый ролик…"
    @State private var externalSeen = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Только на стоянке. Остановите Яндекс Музыку на время отдельной проверки. Ролик не содержит звука или текста песни.")
                if let player {
                    Text("Тестовый ролик готов")
                        .accessibilityIdentifier("probe.video.ready")
                    VideoPlayer(player: player)
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    HStack {
                        Button("Воспроизвести") {
                            externalSeen = player.isExternalPlaybackActive
                            player.seek(to: .zero)
                            player.play()
                        }
                        Button("Пауза") { player.pause() }
                        Spacer()
                        ProbeRoutePicker()
                            .frame(width: 44, height: 44)
                            .accessibilityLabel("Выбрать видеовыход AirPlay")
                    }
                    .buttonStyle(.bordered)
                    TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                        VStack(alignment: .leading) {
                            LabeledContent("Внешнее видео", value: player.isExternalPlaybackActive ? "Активно" : "Нет")
                                .onChange(of: player.isExternalPlaybackActive) { _, active in
                                    if active { externalSeen = true }
                                    else if externalSeen { player.pause() }
                                }
                            LabeledContent("Внешний вывод замечен", value: externalSeen ? "Да" : "Нет")
                            let seconds = player.currentTime().seconds
                            LabeledContent("Позиция", value: seconds.isFinite ? String(format: "%.1f с", seconds) : "—")
                        }
                    }
                    if let movieURL {
                        ShareLink(item: movieURL) {
                            Label("Сохранить нейтральный MP4", systemImage: "square.and.arrow.up")
                        }
                    }
                    Text("Выберите автомобиль, только если он есть в системном списке видеоустройств. Сравните смену цветов на экране машины и iPhone. Звуковое подключение CarPlay само по себе не подтверждает поддержку видео. MP4 можно отдельно проверить в штатном видеоплеере ГУ, если он предусмотрен. Это не синхронизация с Яндекс Музыкой.")
                        .font(.footnote)
                } else {
                    Text(message)
                }
            }
            .padding()
        }
        .navigationTitle("Видеовыход")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                let url = try await ProbeMovie.make()
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: url)
                    return
                }
                movieURL = url
                let value = AVPlayer(url: url)
                value.allowsExternalPlayback = true
                value.isMuted = true
                player = value
            } catch is CancellationError {
                return
            } catch {
                message = "Не удалось создать тестовый ролик: \(error.localizedDescription)"
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { player?.pause() }
        }
        .onDisappear {
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            player = nil
            if let movieURL { try? FileManager.default.removeItem(at: movieURL) }
            movieURL = nil
        }
    }
}

struct ProbeRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
