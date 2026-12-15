import ActivityKit
import SwiftUI

struct DiagnosticsScreen: View {
    let model: PlayerModel

    var body: some View {
        List {
            NavigationLink("Синхронизация") { TimingDiagnosticsScreen(model: model) }
            Section("Сеанс") {
                LabeledContent("Версия", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
                LabeledContent("iOS", value: UIDevice.current.systemVersion)
                LabeledContent("Источник", value: model.mode.label)
                LabeledContent("Ynison", value: model.usesTimer ? "Выключен" : model.remoteStatus)
                LabeledContent("Токен", value: model.hasToken ? "Сохранён" : "Отсутствует")
                LabeledContent("Устройства iOS", value: String(model.devices.count))
                if model.mode == .ynison, let anchor = model.remoteAnchor {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let age = anchor.observedAt.duration(to: model.clock.now)
                        LabeledContent("Последний кадр", value: "\(age.components.seconds) с назад")
                    }
                }
            }
            Section("Текст") {
                LabeledContent("Строки с метками", value: String(model.lines.count))
                LabeledContent("Автопоиск LRCLIB", value: model.autoSearch ? "Включён" : "Выключен")
                if !model.searchStatus.isEmpty { Text(model.searchStatus) }
            }
            Section("Фоновая работа") {
                NavigationLink("Фоновая диагностика") { MotionProbeScreen(model: model) }
                    .accessibilityIdentifier("motion.open")
                Text("Добровольный тест CoreLocation и доставки кадров. Не заменяет штатную парковочную блокировку.")
                    .font(.footnote)
            }
            Section("Проверка автомобильного дисплея") {
                NavigationLink("Проверка видеовыхода") { VideoRouteProbeScreen() }
                NavigationLink("Отчёт Cityray") { CityrayDisplayReport() }
                    .accessibilityIdentifier("cityray.open")
                NavigationLink("Текст на внешнем экране") { ParkedVideoScreen(model: model) }
                Text("Штатный AirPlay Video. Проверка на стоянке, отдельно от музыки. Наличие маршрута не подтверждает положение P.")
                    .font(.footnote)
            }
            Section("Live Activity") {
                LabeledContent("Разрешение iOS", value: ActivityAuthorizationInfo().areActivitiesEnabled ? "Есть" : "Отключено")
                LabeledContent("Активных карточек", value: String(Activity<PlayerActivity>.activities.count))
                Text("После блокировки iOS может приостановить обновления. Видимость в CarPlay проверяйте на стоянке.")
                    .font(.footnote)
            }
        }
        .navigationTitle("Диагностика")
        .navigationBarTitleDisplayMode(.inline)
    }
}
