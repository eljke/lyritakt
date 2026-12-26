import Foundation

public struct YnisonJournal {
    private var entries: [String] = []
    private var deviceAliases: [String: Int] = [:]
    private var trackAliases: [String: Int] = [:]
    private let started = ContinuousClock().now
    public var count: Int { entries.count }

    public init() {}

    public mutating func event(_ message: String) {
        let elapsed = started.duration(to: ContinuousClock().now).components
        let ms = elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000
        entries.append("+\(ms)ms " + String(message.prefix(2000)))
        if entries.count > 1200 { entries.removeFirst(entries.count - 1200) }
    }

    private mutating func device(_ id: String?) -> String {
        guard let id, !id.isEmpty else { return "-" }
        if id == "server-paused-on-active-device-disconnecting" { return "server-disconnect" }
        if let n = deviceAliases[id] { return "d\(n)" }
        guard deviceAliases.count < 512 else { return "d-overflow" }
        let n = deviceAliases.count + 1
        deviceAliases[id] = n
        return "d\(n)"
    }

    private mutating func track(_ id: String?) -> String {
        guard let id else { return "-" }
        if let n = trackAliases[id] { return "t\(n)" }
        guard trackAliases.count < 512 else { return "t-overflow" }
        let n = trackAliases.count + 1
        trackAliases[id] = n
        return "t\(n)"
    }

    public mutating func record(_ state: YnisonWire.State, chosenID: String?, effective: PlaybackAnchor?,
                                confidence: YnisonWire.PlaybackConfidence) {
        let active = device(state.activeID)
        let status = device(state.statusDeviceID)
        let queue = device(state.queueDeviceID)
        let chosen = device(chosenID)
        let song = track(state.track?.id)
        var roster: [String] = []
        for row in state.devices.prefix(40) {
            let alias = device(row.id)
            let canPlay = row.canBePlayer.map { $0 ? "player" : "controller" } ?? "?"
            roster.append("\(alias):\(row.isIOS ? "iOS" : "other"):\(row.isOnline ? "online" : "offline"):\(canPlay)")
        }
        func n(_ value: Int?) -> String { value.map(String.init) ?? "-" }
        event("state track=\(song) active=\(active) statusAuthor=\(status) queueAuthor=\(queue) selected=\(chosen) queueCount=\(state.queueItemCount) statusTime=\(n(state.statusTimestampMS)) queueTime=\(n(state.queueTimestampMS)) frameTime=\(n(state.frameTimestampMS)) version=\(n(state.statusVersion)) rawPos=\(n(state.rawProgressMS)) duration=\(n(state.anchor?.durationMS)) rawPaused=\(state.anchor.map { String($0.isPaused) } ?? "-") speed=\(state.anchor.map { String($0.speed) } ?? "-") effectivePos=\(n(effective?.positionMS)) effectivePaused=\(effective.map { String($0.isPaused) } ?? "-") confidence=\(confidence.rawValue) authoritative=\(state.isStatusAuthoritative)")
        event("devices count=\(state.devices.count) " + roster.joined(separator: ","))
    }

    public func export(version: String, os: String) -> String {
        (["LyriTakt Ynison journal v1", "app=\(version) iOS=\(os) entries=\(count)", "Relative milliseconds; aliases are local to this journal."] + entries).joined(separator: "\n")
    }
}
