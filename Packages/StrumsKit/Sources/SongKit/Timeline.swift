import ChordKit
import Foundation

/// Something that happens at a known moment in a performance.
public enum TimelineEvent: Hashable, Sendable {
    case sectionStart(name: String, kind: SectionKind)
    /// A chord change. `sounding` is the pitch the listener hears; `shape` is
    /// what the player frets, which differs whenever a capo is on.
    case chordChange(sounding: Chord, shape: Chord)
    case beat(index: Int, isDownbeat: Bool)
    case strum(direction: StrumDirection, accent: Bool)
    case lyric(text: String, endsLine: Bool)
}

public struct TimedEvent: Hashable, Sendable {
    public let time: TimeInterval
    public let event: TimelineEvent

    public init(time: TimeInterval, event: TimelineEvent) {
        self.time = time
        self.event = event
    }
}

/// A compiled performance: every event with an absolute time, sorted.
///
/// This is the single artefact the audio sequencer, the falling-chord
/// renderer, the lyric view and the strum scorer all read from. They cannot
/// disagree about when something happens, because there is only one answer to
/// consult. Nothing here is mutable and nothing is derived at playback time.
public struct Timeline: Hashable, Sendable {
    public let events: [TimedEvent]
    public let duration: TimeInterval
    /// Seconds per beat at the compiled tempo, kept for renderers that need to
    /// size a bar or a lead-in without re-deriving it.
    public let secondsPerBeat: TimeInterval

    public init(events: [TimedEvent], duration: TimeInterval, secondsPerBeat: TimeInterval) {
        self.events = events
        self.duration = duration
        self.secondsPerBeat = secondsPerBeat
    }

    public var isEmpty: Bool { events.isEmpty }

    /// Index of the first event at or after `time`. O(log n).
    public func firstIndex(atOrAfter time: TimeInterval) -> Int {
        var low = 0
        var high = events.count
        while low < high {
            let mid = (low + high) / 2
            if events[mid].time < time {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    /// Events falling in `range`, lower bound inclusive, upper exclusive.
    ///
    /// The renderer calls this once per frame for its visible window, so it
    /// binary-searches rather than filtering the whole array.
    public func events(in range: Range<TimeInterval>) -> ArraySlice<TimedEvent> {
        let start = firstIndex(atOrAfter: range.lowerBound)
        let end = firstIndex(atOrAfter: range.upperBound)
        return events[start..<end]
    }

    /// Every chord change, in order. Precomputed for the falling-chord lane and
    /// for the chord-diagram strip, which both need lookahead.
    public var chordChanges: [(time: TimeInterval, sounding: Chord, shape: Chord)] {
        events.compactMap { timed in
            guard case let .chordChange(sounding, shape) = timed.event else { return nil }
            return (timed.time, sounding, shape)
        }
    }

    /// The chord sounding at `time`, or nil before the first change.
    public func chord(at time: TimeInterval) -> (sounding: Chord, shape: Chord)? {
        var result: (Chord, Chord)?
        for timed in events {
            guard timed.time <= time else { break }
            if case let .chordChange(sounding, shape) = timed.event {
                result = (sounding, shape)
            }
        }
        return result
    }
}
