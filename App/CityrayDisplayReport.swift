import AVFoundation
import PlaybackCore
import SwiftUI
import UIKit

@MainActor
struct CityrayDisplayReport: View {
    @State private var evidence = DisplayEvidence()
    @State private var connection = Connection.unknown
    @State private var firmware = ""
    @State private var audioPortTypes: [String] = []
    @State private var carAudioReported = false

    private enum Connection: String, CaseIterable {
        case unknown = "Не указано"
        case wired = "USB"
        case wireless = "Беспроводное"
    }

    var body: some View {
        Form {
            Section("Только на стоянке") {
                Text("Автомобиль в P, стояночный тормоз включён. Не проверяйте переход в движение. Здесь фиксируются наблюдения, а не разрешение на показ текста в автомобиле.")
                LabeledContent("iOS", value: UIDevice.current.systemVersion)
                Picker("Подключение", selection: $connection) {
                    ForEach(Connection.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                TextField("Версия ПО ГУ (не VIN)", text: $firmware)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            Section("Звук и карточка") {
                Button("Обновить типы аудиовыходов") { refreshAudioRoute() }
                LabeledContent("Типы выходов iOS", value: audioPortTypes.isEmpty ? "—" : audioPortTypes.joined(separator: ", "))
                LabeledContent("Системный carAudio", value: carAudioReported ? "Есть" : "Нет")
                observationPicker("Музыка через CarPlay", selection: $evidence.carPlayAudio)
                observationPicker("Карточка метаданных", selection: $evidence.metadataCard)
                Text("Тип аудиопорта — дополнительное наблюдение. Даже carAudio не означает, что видео или положение P доступны.")
                    .font(.footnote)
            }
            Section("Штатный видеовыход") {
                NavigationLink("Открыть нейтральный видеотест") { VideoRouteProbeScreen() }
                observationPicker("Авто в видеопикере", selection: $evidence.videoRoute)
                observationPicker("Ролик виден на ГУ", selection: $evidence.visibleVideo)
                Toggle("AVPlayer показал «Активно»", isOn: $evidence.externalPlaybackReported)
                Text("Отметьте только то, что действительно увидели в видеотесте. Показатель AVPlayer не удостоверяет тип экрана или состояние парковки.")
                    .font(.footnote)
            }
            Section("Результат") {
                Text(findingLabel)
                    .accessibilityIdentifier("cityray.finding")
                Text("Это результат конкретного сеанса, не сертификация совместимости. Штатная парковочная блокировка и синхронизация песен остаются отдельными проверками.")
                    .font(.footnote)
                ShareLink(item: report) {
                    Label("Поделиться отчётом", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("cityray.share")
                Button("Сбросить наблюдения", role: .destructive) {
                    evidence = DisplayEvidence()
                    connection = .unknown
                    firmware = ""
                    refreshAudioRoute()
                }
            }
        }
        .navigationTitle("Проверка Cityray")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refreshAudioRoute() }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { _ in
            refreshAudioRoute()
        }
    }

    private func observationPicker(_ title: String, selection: Binding<DisplayEvidence.Observation>) -> some View {
        Picker(title, selection: selection) {
            ForEach(DisplayEvidence.Observation.allCases, id: \.self) {
                Text(label($0)).tag($0)
            }
        }
    }

    private func label(_ observation: DisplayEvidence.Observation) -> String {
        switch observation {
        case .notTested: return "Не проверено"
        case .absent: return "Нет"
        case .present: return "Да"
        }
    }

    private var findingLabel: String {
        switch evidence.videoFinding {
        case .unverified: return "Видеовыход не проверен"
        case .routeNotFound: return "Видеомаршрут не найден в этом тесте"
        case .routeOnly: return "Есть сигнал маршрута, но нет визуального подтверждения"
        case .visualOnly: return "Визуальное наблюдение без полного подтверждения маршрута"
        case .observedExternalVideo: return "Внешнее видео наблюдалось в этом сеансе"
        }
    }

    private func refreshAudioRoute() {
        // Read-only: do not activate or change another app's audio session.
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        audioPortTypes = Array(Set(outputs.map { $0.portType.rawValue })).sorted()
        carAudioReported = outputs.contains { $0.portType == .carAudio }
    }

    private var report: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        let firmwareValue = String(firmware.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        return """
        LyriTakt \(version) (\(build)) — отчёт проверки Cityray
        iOS: \(UIDevice.current.systemVersion)
        Подключение: \(connection.rawValue)
        ПО ГУ: \(firmwareValue.isEmpty ? "Не указано" : firmwareValue)
        Аудиопорты (только типы): \(audioPortTypes.joined(separator: ", "))
        Музыка через CarPlay: \(label(evidence.carPlayAudio))
        Карточка метаданных: \(label(evidence.metadataCard))
        Автомобиль в видеопикере: \(label(evidence.videoRoute))
        Ролик на ГУ: \(label(evidence.visibleVideo))
        AVPlayer external playback: \(evidence.externalPlaybackReported ? "Отмечено" : "Не отмечено")
        Вывод: \(findingLabel)
        Парковочная блокировка: не подтверждена этим отчётом.
        """
    }
}
