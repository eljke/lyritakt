import PlaybackCore
import SwiftUI

@main
struct LyriTaktApp: App {
    var body: some Scene {
        WindowGroup {
            PlayerScreen()
                .tint(Color.accentColor)
                #if targetEnvironment(simulator)
                .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("--ui-dark") ? .dark :
                                      (ProcessInfo.processInfo.arguments.contains("--ui-light") ? .light : nil))
                .task {
                    guard ProcessInfo.processInfo.arguments.contains("--render-demo-video") else { return }
                    let demo = PlayerModel()
                    guard let timeline = VideoTimeline(lines: demo.lines, durationMS: demo.demoAnchor.durationMS, offsetMS: 0)
                    else { return }
                    do {
                        let url = try await ProbeMovie.make(timeline: timeline)
                        try FileManager.default.moveItem(at: url, to: URL.documentsDirectory.appendingPathComponent("synthetic-cues.mp4"))
                    } catch { print("Demo video rendering failed") }
                }
                #endif
        }
    }
}
