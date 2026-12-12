import SwiftUI

struct MotionProbeScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    let model: PlayerModel
    @State private var includeRemote = false

    private var probe: MotionProbe { model.motionProbe }
    private var remoteAvailable: Bool { model.mode == .ynison && model.hasToken }

    var body: some View {
        Form {
            Section("Сеанс до 2 минут") {
                Text("Проверка доставки событий движения и, по выбору, состояния плеера при блокировке iPhone. Запускайте на стоянке. Отсутствие движения не доказывает положение P.")
                Text("Запрашивается разрешение при использовании. Система может показать индикатор фоновой геолокации. Координаты не сохраняются и не передаются. Функция выключена по умолчанию.")
                    .font(.footnote)
                Toggle("Проверять Ynison в фоне", isOn: $includeRemote)
                    .disabled(!remoteAvailable || probe.isActive)
                    .accessibilityIdentifier("motion.remote")
                if !remoteAvailable {
                    Text("Для проверки Ynison сначала подключите аккаунт и выберите источник Яндекс Музыка.")
                        .font(.footnote)
                }
                Button(probe.isActive ? "Остановить проверку" : "Начать проверку") {
                    if probe.isActive { probe.stop() }
                    else { probe.start(includeRemote: includeRemote && remoteAvailable) }
                }
                .accessibilityIdentifier("motion.toggle")
                .disabled(!probe.isActive && scenePhase != .active)
                Text(probe.status)
                    .accessibilityIdentifier("motion.status")
            }
            Section("Результаты текущего сеанса") {
                LabeledContent("События геолокации", value: String(probe.locationEvents))
                LabeledContent("События в фоне", value: String(probe.backgroundLocationEvents))
                LabeledContent("Кадры Ynison в фоне", value: String(probe.backgroundRemoteFrames))
                LabeledContent("Отправки ActivityKit в фоне", value: String(probe.backgroundActivitySubmissions))
                LabeledContent("Макс. интервал кадров", value: probe.backgroundRemoteFrames > 1 ? String(format: "%.1f с", probe.maxRemoteGapSeconds) : "—")
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    if let anchor = model.remoteAnchor {
                        LabeledContent("Возраст позиции", value: "\(max(0, anchor.observedAt.duration(to: model.clock.now).components.seconds)) с")
                    } else {
                        LabeledContent("Возраст позиции", value: "—")
                    }
                }
                Text("Отправка ActivityKit не подтверждает отображение на экране. Нулевые счётчики не доказывают непрерывную работу. Текст в автомобильной карточке на физических устройствах отключён.")
                    .font(.footnote)
            }
        }
        .navigationTitle("Фоновая диагностика")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenePhase) { _, _ in probe.expireIfNeeded() }
        .onDisappear { probe.stop(reason: "Экран диагностики закрыт") }
    }
}
