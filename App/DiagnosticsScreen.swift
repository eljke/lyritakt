import ActivityKit
import CoreTransferable
import PlaybackCore
import SwiftUI
import UniformTypeIdentifiers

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
                if model.track != nil {
                    LabeledContent("Источник позиции", value: model.anyPlaybackDevice ? "Аккаунт" : (model.inferredFromStatus ? "Последний статус iPhone" : "Активный плеер"))
                } else if model.queueSearchLink != nil {
                    LabeledContent("Очередь", value: "Песня без активного плеера")
                }
                LabeledContent("Кадры Ynison", value: String(model.syncMetrics.receivedFrames))
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = model.retryRemaining(at: context.date)
                    if remaining > 0 {
                        LabeledContent("Повтор через", value: "\(remaining / 60) мин \(remaining % 60) с")
                            .monospacedDigit()
                    }
                }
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
                ShareLink(item: YnisonJournalExport(
                    text: model.ynisonLog.export(version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?", os: UIDevice.current.systemVersion),
                    version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown",
                    profile: model.useMobileYnisonProfile ? "mobile" : "web",
                    date: Date()), preview: SharePreview("Журнал Ynison", image: Image(systemName: "doc.text"))) {
                    Label("Поделиться журналом (.txt)", systemImage: "square.and.arrow.up")
                }
                Button("Отметить начало теста") { model.markYnisonLog() }
                Button("Очистить журнал", role: .destructive) { model.clearYnisonLog() }
                Text("Последние 1200 событий, включая переходы в фон и ожидание сервера. Экспорт UTF-8 TXT. Без токенов, названий песен, билетов и настоящих ID. Отправляется только по вашему действию.")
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
        case .serverCodes(let http, let grpc, let code, let goAway, let backoff):
            return "HTTP \(http.map(String.init) ?? "—") · gRPC \(grpc.map(String.init) ?? "—") · Ynison \(code.map(String.init) ?? "—") · go-away \(goAway) с · backoff \(backoff.map(String.init).joined(separator: ":")) мс"
        case .unknown: return "Не удалось завершить запрос"
        }
    }
}

private struct YnisonJournalExport: Transferable, Sendable {
    let text: String
    let version: String
    let profile: String
    let date: Date

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { item in
            let formatter = ISO8601DateFormatter()
            let stamp = formatter.string(from: item.date).replacingOccurrences(of: ":", with: "-")
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("YnisonExports", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            // Bound temporary exports without removing a file currently shared
            if let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) {
                for file in files {
                    if let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                       item.date.timeIntervalSince(modified) > 86400 {
                        try? FileManager.default.removeItem(at: file)
                    }
                }
            }
            let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("LyriTakt-\(item.version)-\(item.profile)-\(stamp).txt")
            try Data(item.text.utf8).write(to: url, options: [.atomic, .completeFileProtection])
            return SentTransferredFile(url)
        }
    }
}
