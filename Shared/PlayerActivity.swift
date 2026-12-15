import ActivityKit
import Foundation

struct PlayerActivity: ActivityAttributes {
    enum Playback: String, Codable, Hashable {
        case playing, paused, disconnected, demo
    }

    struct Lyrics: Codable, Hashable {
        var index: Int?
        var previous: String?
        var current: String?
        var next: String?
    }

    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var playback: Playback
        var lyrics: Lyrics? = nil
        var timer: ClosedRange<Date>? = nil
        var manual: Bool? = nil
        var updatesPaused: Bool? = nil
    }

    static var labLyricsEnabled: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }
}
