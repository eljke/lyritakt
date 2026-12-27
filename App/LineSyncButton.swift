import PlaybackCore
import SwiftUI

@MainActor
struct LineSyncButton: View {
    let model: PlayerModel
    @State private var choosing = false

    var body: some View {
        if model.mode == .manual && model.hasSong {
            Button("Синхронизировать по строке", systemImage: "text.magnifyingglass") {
                choosing = true
            }
            .sheet(isPresented: $choosing) {
                LinePicker(model: model)
            }
        }
    }
}

@MainActor
private struct LinePicker: View {
    let model: PlayerModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let matches = LRC.searchableLines(in: model.lines, query: query, durationMS: model.demoAnchor.durationMS)
        NavigationStack {
            List {
                Section {
                    ForEach(matches, id: \.startMS) { line in
                        Button {
                            guard model.mode == .manual else { return }
                            model.setDemo(position: line.startMS, paused: false)
                            dismiss()
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 14) {
                                Text(Duration.milliseconds(line.startMS).formatted(.time(pattern: .minuteSecond)))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Text(line.text)
                                    .multilineTextAlignment(.leading)
                                    .foregroundStyle(.primary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("cue.\(line.startMS)")
                    }
                } header: {
                    Text("Нажмите на строку, когда услышите её. Текст пойдёт с этого места.")
                        .textCase(nil)
                }
            }
            .overlay {
                if matches.isEmpty { ContentUnavailableView.search(text: query) }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Слова песни")
            .navigationTitle("Какая строка звучит?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
            }
        }
    }
}
