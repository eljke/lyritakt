import PlaybackCore
import SwiftUI
import UniformTypeIdentifiers
import UIKit

@MainActor
struct TimingDiagnosticsScreen: View {
    let model: PlayerModel
    private var statistics: KaraokeTimingMonitor.Statistics { model.karaokeStatistics }
    private var controlDelayMS: Int? { model.karaokeDelay }
    @State private var exportDocument: KaraokeMetricsDocument?
    @State private var exporting = false
    @State private var exportError: String?

    var body: some View {
        ScrollView {
            metrics.padding()
        }
        .navigationTitle("Синхронизация")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $exporting, document: exportDocument, contentType: .json,
                      defaultFilename: "LyriTakt-diagnostics") { result in
            if case .failure = result { exportError = "Не удалось сохранить диагностический отчёт" }
            exportDocument = nil
        }
        .alert("Экспорт диагностики", isPresented: Binding(
            get: { exportError != nil }, set: { if !$0 { exportError = nil } }
        )) {
            Button("Закрыть", role: .cancel) { exportError = nil }
        } message: { Text(exportError ?? "") }
    }

    private var metrics: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Локальная задержка выбора строки")
                .font(.caption.weight(.semibold))
            Text("Замеры: \(statistics.samples) · медиана: \(ms(statistics.medianMS)) · P95: \(ms(statistics.p95MS))")
                .accessibilityIdentifier("karaoke.metrics")
            Text("Макс.: \(ms(statistics.maximumMS)) · пропуски: \(statistics.skippedCues) · смены опоры: \(statistics.reanchors)")
            Text("Реакция на управление: \(ms(controlDelayMS))")
                .accessibilityIdentifier("karaoke.controlDelay")
            if model.karaokeSource == .ynison {
                Text("Подключения: \(model.syncMetrics.connectionAttempts) · кадры: \(model.syncMetrics.receivedFrames) · тайм-ауты: \(model.syncMetrics.idleTimeouts)")
                Text("Макс. поправка опоры: \(ms(model.syncMetrics.maximumAbsoluteCorrectionMS)) · большие поправки: \(model.syncMetrics.largeCorrections)")
            }
            Button("Экспорт JSON", systemImage: "square.and.arrow.up") { exportMetrics() }
                .accessibilityIdentifier("karaoke.export")
            Text("Не измеряет звук или фактический вывод дисплея.")
                .foregroundStyle(.secondary)
        }
        .font(.caption2.monospacedDigit())
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private func exportMetrics() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let report = KaraokeDiagnosticReport(
            source: model.karaokeSource,
            appVersion: version,
            operatingSystem: UIDevice.current.systemVersion,
            cueSampling: statistics,
            lastControlResponseMS: controlDelayMS,
            recovery: model.karaokeSource == .ynison ? model.syncMetrics : .init()
        )
        do {
            exportDocument = KaraokeMetricsDocument(data: try report.encoded())
            exporting = true
        } catch {
            exportError = "Не удалось сформировать диагностический отчёт"
        }
    }

    private func ms(_ value: Int?) -> String {
        value.map { "\($0) мс" } ?? "—"
    }
}
