import AVFoundation
import SwiftUI

@MainActor
struct ParkedVideoScreen: View {
    @Environment(\.scenePhase) private var phase
    let model: PlayerModel
    @State private var session = ParkedVideoSession()

    var body: some View {
        let source = session.armed ? ParkedVideoSession.Source(model) : nil
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if session.armed {
                    if let player = session.player {
                        MovieSurface(player: player)
                            .aspectRatio(16.0 / 9.0, contentMode: .fit)
                            .background(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text("Видео готово")
                            .font(.caption)
                            .accessibilityIdentifier("video.ready")
                        Text(session.cue)
                            .lineLimit(2)
                            .accessibilityIdentifier("video.cue")
                        if model.mode == .demo {
                            let paused = model.demoAnchor.isPaused
                            Button(paused ? "Запустить таймер" : "Приостановить таймер") {
                                model.setDemo(position: model.position(at: model.clock.now), paused: !paused)
                            }
                            .buttonStyle(.borderedProminent)
                            TimelineView(.periodic(from: .now, by: 0.3)) { _ in
                                Slider(value: Binding(
                                    get: { Double(model.position(at: model.clock.now)) },
                                    set: { model.setDemo(position: Int($0), paused: model.demoAnchor.isPaused) }
                                ), in: 0...Double(model.demoAnchor.durationMS))
                                .accessibilityLabel("Позиция видео")
                            }
                        }
                        HStack {
                            Text("AirPlay Video")
                            Spacer()
                            ProbeRoutePicker()
                                .frame(width: 48, height: 48)
                                .accessibilityLabel("Выбрать видеовыход AirPlay")
                        }
                    } else if !model.lines.isEmpty {
                        ProgressView()
                    }
                    Text(session.status).font(.footnote)
                    Button("Завершить показ", role: .destructive) { session.stop() }
                        .buttonStyle(.bordered)
                    Text("Блокировка iPhone завершит показ.")
                        .font(.footnote)
                } else {
                    Text("Для пассажиров").font(.title2.bold())
                    Text("Сначала текст появится на iPhone. Для показа на другом экране выберите его в AirPlay. Доступность экрана определяет система.")
                    Button("Собрать видео") { session.begin(model) }
                        .buttonStyle(.borderedProminent)
                    if !session.status.isEmpty { Text(session.status).foregroundStyle(.secondary) }
                    Text("Видео без звука, до 15 минут и 600 меток. В демо таймер запускается вручную. В режиме Яндекс Музыки нужен актуальный источник Ynison с текстом.")
                        .font(.footnote)
                }
            }
            .padding()
            .frame(maxWidth: 680, alignment: .leading)
        }
        .navigationTitle("Видео с текстом")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: source) {
            if let source { await session.follow(model, source: source) }
        }
        .onChange(of: phase) { _, value in
            if value == .background {
                session.stop("Показ завершён при переходе в фон")
            }
        }
        .onDisappear { session.stop() }
    }
}

private struct MovieSurface: UIViewRepresentable {
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    let player: AVPlayer

    func makeUIView(context: Context) -> Surface { Surface() }

    func updateUIView(_ view: Surface, context: Context) {
        (view.layer as? AVPlayerLayer)?.player = player
    }
}
