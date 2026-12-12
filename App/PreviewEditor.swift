import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct PreviewEditor: View {
    @Environment(\.dismiss) private var dismiss
    let model: PlayerModel
    @State private var text = ""
    @State private var message = ""
    @State private var chooseFile = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Button("Открыть файл", systemImage: "folder") { chooseFile = true }
                Text("Или вставьте строки с метками времени, например [00:01.50]Начало. Текст останется в памяти приложения.")
                    .foregroundStyle(.secondary)
                    .font(.subheadline)
                TextEditor(text: $text)
                    .font(.body.monospaced())
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel("Текст LRC")
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(.tertiary))
                if !message.isEmpty { Text(message).foregroundStyle(.red) }
            }
            .padding()
            .navigationTitle("Свой LRC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Показать") {
                        do {
                            try model.openPreview(text)
                            dismiss()
                        } catch {
                            message = "Проверьте метки времени и размер текста до 512 КБ."
                        }
                    }
                    .disabled(text.isEmpty)
                }
            }
            .fileImporter(isPresented: $chooseFile, allowedContentTypes: [.data]) { result in
                do {
                    text = try PlayerModel.readLyrics(from: result.get())
                    message = ""
                } catch {
                    message = "Нужен файл UTF-8 размером до 512 КБ."
                }
            }
        }
    }
}
