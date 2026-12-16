import ActivityKit
import PlaybackCore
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
                LabeledContent("Устройства iOS", value: "Онлайн: \(model.devices.count) из \(model.knownIOSCount)")
                LabeledContent("Кадры Ynison", value: String(model.syncMetrics.receivedFrames))
                if !model.lastYnisonStateSummary.isEmpty {
                    Text(model.lastYnisonStateSummary).font(.footnote)
                        .textSelection(.enabled)
                }
                if let diagnostic = model.lastYnisonDiagnostic {
                    LabeledContent("Этап", value: diagnostic.stage.title)
                    LabeledContent("Ошибка", value: diagnostic.reason.title)
                }
                if model.mode == .ynison, let anchor = model.remoteAnchor {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let age = anchor.observedAt.duration(to: model.clock.now)
                        LabeledContent("Последний кадр", value: "\(age.components.seconds) с назад")
                    }
                }
            }
            Section("Журнал Ynison") {
                LabeledContent("Записей", value: String(model.ynisonLog.count))
                ShareLink(item: model.ynisonLog.export(version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?", os: UIDevice.current.systemVersion)) {
                    Label("Поделиться журналом", systemImage: "square.and.arrow.up")
                }
                Button("Отметить начало теста") { model.markYnisonLog() }
                Button("Очистить журнал", role: .destructive) { model.clearYnisonLog() }
                Text("Последние 1200 событий в памяти приложения. Без токенов, названий песен, билетов и настоящих ID. Отправляется только по вашему действию.")
                    .font(.footnote)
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

private extension YnisonDiagnostic.Stage {
    var title: String {
        switch self {
        case .redirect: return "Поиск сервера Ynison"
        case .registration: return "Регистрация на сервере"
        case .state: return "Чтение состояния плеера"
        }
    }
}

private extension YnisonDiagnostic.Reason {
    var title: String {
        switch self {
        case .http(let code): return "HTTP \(code)"
        case .network(let code): return "Ошибка сети \(code)"
        case .closed(let code): return "WebSocket закрыт (\(code))"
        case .timeout: return "Сервер не ответил вовремя"
        case .invalidFrame: return "Неизвестный формат ответа"
        case .server: return "Сервер отклонил запрос"
        case .serverCodes(let http, let grpc, let code):
            return "HTTP \(http.map(String.init) ?? "—") · gRPC \(grpc.map(String.init) ?? "—") · Ynison \(code.map(String.init) ?? "—")"
        case .unknown: return "Не удалось завершить запрос"
        }
    }
}
