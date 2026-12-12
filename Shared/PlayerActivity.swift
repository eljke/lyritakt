import ActivityKit
import Foundation

struct PlayerActivity: ActivityAttributes {
    enum Playback: String, Codable, Hashable {
        case playing, paused, disconnected, demo
    }

    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var playback: Playback
    }
}
