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

private struct ProbeRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

private enum ProbeMovie {
    enum Failure: LocalizedError {
        case writer, buffer, timeout
        var errorDescription: String? {
            switch self {
            case .writer: return "Ошибка кодирования видео"
            case .buffer: return "Не удалось выделить кадр"
            case .timeout: return "Кодирование заняло слишком много времени"
            }
        }
    }

    static func make() async throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("route-probe-\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        var completed = false
        defer {
            if !completed {
                if writer.status == .writing { writer.cancelWriting() }
                try? FileManager.default.removeItem(at: url)
            }
        }

        let width = 480
        let height = 270
        let fps: Int32 = 10
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )
        guard writer.canAdd(input) else { throw Failure.writer }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failure.writer }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else { throw Failure.buffer }

        let colors: [UInt32] = [0xFF2458A6, 0xFF26834A, 0xFFAB3D42]
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(15))
        for frame in 0..<90 {
            while !input.isReadyForMoreMediaData {
                try Task.checkCancellation()
                guard writer.status == .writing else { throw writer.error ?? Failure.writer }
                guard clock.now < deadline else { throw Failure.timeout }
                try await Task.sleep(for: .milliseconds(10))
            }
            try Task.checkCancellation()
            var pixel: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixel) == kCVReturnSuccess,
                  let pixel else { throw Failure.buffer }
            CVPixelBufferLockBaseAddress(pixel, [])
            if let base = CVPixelBufferGetBaseAddress(pixel) {
                let stride = CVPixelBufferGetBytesPerRow(pixel)
                let color = colors[frame / 30]
                for y in 0..<height {
                    let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt32.self)
                    for x in 0..<width {
                        // Three color sections; the white bar advances once per frame.
                        row[x] = x < (frame % 30 + 1) * width / 30 && y > height - 24
                            ? 0xFFFFFFFF : color
                    }
                }
            } else {
                CVPixelBufferUnlockBaseAddress(pixel, [])
                throw Failure.buffer
            }
            CVPixelBufferUnlockBaseAddress(pixel, [])
            guard adaptor.append(pixel, withPresentationTime: CMTime(value: Int64(frame), timescale: fps))
            else { throw writer.error ?? Failure.writer }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 90, timescale: fps))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure.writer }
        completed = true
        return url
    }
}
