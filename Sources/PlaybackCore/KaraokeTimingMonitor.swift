import Foundation

/// Measures the lateness of a locally sampled cue against its predicted
/// boundary on an unchanged anchor. It does not measure sound or display latency.
public struct KaraokeTimingMonitor: Sendable {
    public struct Statistics: Equatable, Codable, Sendable {
        public let samples: Int
        public let medianMS: Int?
        public let p95MS: Int?
        public let maximumMS: Int?
        public let skippedCues: Int
        public let reanchors: Int
    }

    private struct Sample: Sendable {
        let anchor: PlaybackAnchor
        let offset: Int
        let index: Int?
        let position: Int
    }

    private var previous: Sample?
    private var delays: [Int] = []
    private var sortedDelays: [Int] = []
    private var skipped = 0
    private var changes = 0
    public init() {}

    public mutating func breakSequence() {
        previous = nil
    }

    public mutating func record(frame: KaraokeFrame, anchor: PlaybackAnchor?, offsetMS: Int) {
        guard let anchor, [.singing, .instrumental, .beforeFirstLine].contains(frame.phase) else {
            breakSequence()
            return
        }
        let sample = Sample(anchor: anchor, offset: offsetMS, index: frame.index,
                            position: frame.adjustedPositionMS)
        defer { previous = sample }
        guard let previous else { return }

        guard previous.anchor == anchor, previous.offset == offsetMS,
              sample.position >= previous.position else {
            changes += 1
            return
        }
        guard !anchor.isPaused, anchor.speed > 0,
              let index = frame.index, let start = frame.cueStartMS else { return }
        let oldIndex = previous.index ?? -1
        guard index > oldIndex else { return }
        if index > oldIndex + 1 {
            skipped += index - oldIndex - 1
            return
        }
        guard previous.position < start, sample.position >= start else { return }
        let lag = Double(sample.position - start) / anchor.speed
        guard lag.isFinite, lag >= 0, lag <= Double(Int32.max) else { return }
        delays.append(Int(lag.rounded()))
        if delays.count > 120 { delays.removeFirst(delays.count - 120) }
        sortedDelays = delays.sorted()
    }

    public var statistics: Statistics {
        let sorted = sortedDelays
        func percentile(_ fraction: Double) -> Int? {
            guard !sorted.isEmpty else { return nil }
            let index = max(0, Int(ceil(Double(sorted.count) * fraction)) - 1)
            return sorted[index]
        }
        return .init(samples: sorted.count, medianMS: percentile(0.5),
                     p95MS: percentile(0.95), maximumMS: sorted.last,
                     skippedCues: skipped, reanchors: changes)
    }
}
