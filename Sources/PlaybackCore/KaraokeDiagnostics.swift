import Foundation

public enum KaraokeSamplingPolicy {
    public static func delay(frame: KaraokeFrame, lines: [TimedLine], speed: Double) -> Duration {
        if frame.paused || frame.phase == .finished || frame.phase == .disconnected ||
            frame.phase == .noLyrics || !speed.isFinite || speed <= 0 {
            return .milliseconds(250)
        }
        let upcoming = frame.index.map { $0 + 1 } ?? 0
        if lines.indices.contains(upcoming) {
            let remaining = Double(lines[upcoming].startMS - frame.adjustedPositionMS) / speed
            if remaining <= 300 { return .milliseconds(50) }
        }
        return .milliseconds(150)
    }
}

/// Explicit allowlist of export fields. No raw frames, lyrics, account IDs,
/// tokens, coordinates, device names, network URLs or absolute timestamps.
public struct KaraokeDiagnosticReport: Codable, Equatable, Sendable {
    public enum Source: String, Codable, Sendable { case demo, manual, ynison }
    public let schemaVersion: Int
    public let source: Source
    public let appVersion: String
    public let operatingSystem: String
    public let cueSampling: KaraokeTimingMonitor.Statistics
    public let lastControlResponseMS: Int?
    public let recovery: SyncRecoveryMetrics

    public init(source: Source, appVersion: String, operatingSystem: String,
                cueSampling: KaraokeTimingMonitor.Statistics, lastControlResponseMS: Int?,
                recovery: SyncRecoveryMetrics) {
        schemaVersion = 1
        self.source = source
        self.appVersion = appVersion
        self.operatingSystem = operatingSystem
        self.cueSampling = cueSampling
        self.lastControlResponseMS = lastControlResponseMS
        self.recovery = recovery
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
