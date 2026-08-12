import Foundation
import SongKit

/// Compares when the player strummed against when the chart said to.
public struct StrumScorer: Sendable {

    public enum Verdict: String, Sendable, Hashable {
        case perfect, early, late, missed
        /// Player struck when nothing was written.
        case extra
    }

    public struct ScoredStrum: Sendable, Hashable {
        public let expectedTime: TimeInterval
        public let detectedTime: TimeInterval?
        /// Detected minus expected. Negative is early.
        public let offset: TimeInterval?
        public let verdict: Verdict
    }

    public struct Score: Sendable {
        public let strums: [ScoredStrum]
        public let extraCount: Int

        public var hitCount: Int {
            strums.filter { $0.verdict != .missed }.count
        }

        public var perfectCount: Int {
            strums.filter { $0.verdict == .perfect }.count
        }

        /// Fraction of written strums that were played within the late window.
        public var accuracy: Double {
            guard !strums.isEmpty else { return 0 }
            return Double(hitCount) / Double(strums.count)
        }

        /// Mean signed offset of the strums that landed. A player who is
        /// consistently 30 ms late is doing something different from one who is
        /// scattered either side, and the display should say so.
        public var meanOffset: TimeInterval? {
            let offsets = strums.compactMap(\.offset)
            guard !offsets.isEmpty else { return nil }
            return offsets.reduce(0, +) / Double(offsets.count)
        }

        /// Spread of the offsets — how steady the player is, independent of
        /// whether they rush or drag.
        public var offsetDeviation: TimeInterval? {
            let offsets = strums.compactMap(\.offset)
            guard offsets.count > 1, let mean = meanOffset else { return nil }
            let variance = offsets.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) }
                / Double(offsets.count - 1)
            return variance.squareRoot()
        }
    }

    /// Within this, a strum reads as on the beat.
    public var perfectWindow: TimeInterval
    /// Beyond this, a strum is not counted as belonging to that beat at all.
    public var hitWindow: TimeInterval

    public init(perfectWindow: TimeInterval = 0.04, hitWindow: TimeInterval = 0.12) {
        self.perfectWindow = perfectWindow
        self.hitWindow = hitWindow
    }

    /// Every moment the chart asks for a strum.
    public static func expectedTimes(in timeline: Timeline) -> [TimeInterval] {
        timeline.events.compactMap { timed in
            guard case .strum = timed.event else { return nil }
            return timed.time
        }
    }

    public func score(expected: [TimeInterval], detected: [TimeInterval]) -> Score {
        let sortedExpected = expected.sorted()
        let sortedDetected = detected.sorted()
        var claimed = [Bool](repeating: false, count: sortedDetected.count)
        var scored: [ScoredStrum] = []

        for expectedTime in sortedExpected {
            // Nearest unclaimed onset. Each played strum can only answer one
            // written one, otherwise a single sloppy strike would satisfy two
            // adjacent beats and inflate the score.
            var bestIndex: Int?
            var bestDistance = Double.infinity
            for (index, detectedTime) in sortedDetected.enumerated() where !claimed[index] {
                let distance = abs(detectedTime - expectedTime)
                if distance < bestDistance {
                    bestDistance = distance
                    bestIndex = index
                }
            }

            guard let index = bestIndex, bestDistance <= hitWindow else {
                scored.append(
                    ScoredStrum(
                        expectedTime: expectedTime,
                        detectedTime: nil,
                        offset: nil,
                        verdict: .missed
                    )
                )
                continue
            }

            claimed[index] = true
            let detectedTime = sortedDetected[index]
            let offset = detectedTime - expectedTime
            let verdict: Verdict = abs(offset) <= perfectWindow
                ? .perfect
                : (offset < 0 ? .early : .late)

            scored.append(
                ScoredStrum(
                    expectedTime: expectedTime,
                    detectedTime: detectedTime,
                    offset: offset,
                    verdict: verdict
                )
            )
        }

        return Score(strums: scored, extraCount: claimed.filter { !$0 }.count)
    }

    public func score(timeline: Timeline, detected: [TimeInterval]) -> Score {
        score(expected: Self.expectedTimes(in: timeline), detected: detected)
    }
}
