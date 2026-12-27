import AppIntents
import Foundation
import Observation
import PlaybackCore

@MainActor
@Observable
final class SharedSongInbox {
    static let shared = SharedSongInbox()
    var link: String?
}

struct SharedSongIntent: AppIntent {
    static var title: LocalizedStringResource = "Найти текст из Яндекс Музыки"
    static var description = IntentDescription("Открывает песню по ссылке. При включённом автопоиске сразу ищет текст.")
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "Ссылка или сообщение")
    var input: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let link = Recording.sharedTrackLink(input) else {
            return .result(dialog: "Нужна ссылка на одну песню с music.yandex.ru.")
        }
        SharedSongInbox.shared.link = link
        return .result(dialog: "Песня передана в LyriTakt.")
    }
}
