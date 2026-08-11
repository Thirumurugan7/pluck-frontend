import ChordKit
import Testing
@testable import SongKit

// MARK: - Fixtures

private func chord(_ symbol: String) -> Chord {
    guard let chord = Chord(symbol: symbol) else {
        fatalError("fixture uses an unparseable chord symbol: \(symbol)")
    }
    return chord
}

/// Three bars at 120 BPM in 4/4, so one beat is exactly 0.5 s and one bar 2 s.
///
/// Verse: | C | G  Am |   Chorus: | F |
private func fixtureSong(
    tempo: Double = 120,
    capo: Int = 0,
    patternID: String? = nil
) -> Song {
    Song(
        id: "fixture",
        title: "Fixture",
        artist: "Test",
        tempo: tempo,
        capo: capo,
        sections: [
            Section(
                name: "Verse 1",
                kind: .verse,
                bars: [
                    .whole(chord("C"), beats: 4),
                    .split(chord("G"), chord("Am"), beats: 4),
                ],
                strummingPatternID: patternID,
                lyrics: [
                    LyricWord(text: "Hello", beat: 0),
                    LyricWord(text: "there", beat: 2, endsLine: true),
                ]
            ),
            Section(
                name: "Chorus",
                kind: .chorus,
                bars: [.whole(chord("F"), beats: 4)],
                strummingPatternID: patternID
            ),
        ]
    )
}

private func times(of timeline: Timeline, matching predicate: (TimelineEvent) -> Bool) -> [Double] {
    timeline.events.filter { predicate($0.event) }.map(\.time)
}

private func isClose(_ a: Double, _ b: Double, tolerance: Double = 1e-9) -> Bool {
    abs(a - b) < tolerance
}

// MARK: - Tests

@Suite("Timeline compilation")
struct TimelineCompilerTests {
    @Test("Beats land on exact multiples of the beat duration")
    func beatGrid() {
        let timeline = TimelineCompiler.compile(fixtureSong())
        let beatTimes = times(of: timeline) { if case .beat = $0 { true } else { false } }

        #expect(beatTimes.count == 12, "three bars of 4/4")
        #expect(beatTimes == (0..<12).map { Double($0) * 0.5 })
    }

    @Test("Beat indices run from zero and mark downbeats at each bar line")
    func beatIndexing() {
        let timeline = TimelineCompiler.compile(fixtureSong())
        var downbeatIndices: [Int] = []
        for timed in timeline.events {
            if case let .beat(index, isDownbeat) = timed.event, isDownbeat {
                downbeatIndices.append(index)
            }
        }
        #expect(downbeatIndices == [0, 4, 8])
    }

    @Test("Chord changes land where the chart puts them")
    func chordTiming() {
        let timeline = TimelineCompiler.compile(fixtureSong())
        let changes = timeline.chordChanges

        #expect(changes.count == 4)
        #expect(changes[0].time == 0.0)
        #expect(changes[0].sounding.name() == "C")
        #expect(changes[1].time == 2.0) // bar 2 downbeat
        #expect(changes[1].sounding.name() == "G")
        #expect(changes[2].time == 3.0) // half way through bar 2
        #expect(changes[2].sounding.name() == "Am")
        #expect(changes[3].time == 4.0) // chorus
        #expect(changes[3].sounding.name() == "F")
    }

    @Test("Duration covers every bar")
    func duration() {
        #expect(TimelineCompiler.compile(fixtureSong()).duration == 6.0)
    }

    @Test("Tempo scale stretches every event uniformly")
    func tempoScaling() {
        let full = TimelineCompiler.compile(fixtureSong())
        let half = TimelineCompiler.compile(
            fixtureSong(),
            options: .init(tempoScale: 0.5)
        )

        #expect(half.secondsPerBeat == full.secondsPerBeat * 2)
        #expect(half.duration == full.duration * 2)
        for (slow, fast) in zip(half.events, full.events) {
            #expect(isClose(slow.time, fast.time * 2))
            #expect(slow.event == fast.event, "scaling must not reorder or alter events")
        }
    }

    @Test("An awkward tempo scale still produces a monotonic timeline")
    func awkwardTempoScale() {
        let timeline = TimelineCompiler.compile(
            fixtureSong(),
            options: .init(tempoScale: 0.6)
        )
        #expect(timeline.events.count > 0)
        for (earlier, later) in zip(timeline.events, timeline.events.dropFirst()) {
            #expect(earlier.time <= later.time, "events must be sorted by time")
        }
    }

    @Test("Capo changes the shape the player frets but not the sounding chord")
    func capoTransposesShapeOnly() {
        let timeline = TimelineCompiler.compile(fixtureSong(capo: 2))
        let first = timeline.chordChanges[0]

        #expect(first.sounding.name() == "C", "the listener still hears C")
        #expect(first.shape.name(preferFlats: true) == "Bb", "the player frets Bb shapes")
    }

    @Test("With no capo the shape and the sounding chord agree")
    func noCapoIsIdentity() {
        let timeline = TimelineCompiler.compile(fixtureSong(capo: 0))
        for change in timeline.chordChanges {
            #expect(change.sounding == change.shape)
        }
    }

    @Test("A capo override beats the chart's own capo")
    func capoOverride() {
        let timeline = TimelineCompiler.compile(
            fixtureSong(capo: 2),
            options: .init(capoOverride: 0)
        )
        #expect(timeline.chordChanges[0].shape.name() == "C")
    }

    @Test("Count-in shifts the song without renumbering its beats")
    func countIn() {
        let timeline = TimelineCompiler.compile(
            fixtureSong(),
            options: .init(countInBars: 1)
        )

        var indexed: [(Double, Int)] = []
        for timed in timeline.events {
            if case let .beat(index, _) = timed.event {
                indexed.append((timed.time, index))
            }
        }

        // Four clicks first, numbered -4...-1, occupying the first two seconds.
        #expect(indexed.prefix(4).map(\.1) == [-4, -3, -2, -1])
        #expect(indexed.prefix(4).map(\.0) == [0.0, 0.5, 1.0, 1.5])

        // The song proper still starts at beat 0, now two seconds in.
        let songStart = indexed.first { $0.1 == 0 }
        #expect(songStart?.0 == 2.0)
        #expect(timeline.chordChanges[0].time == 2.0)
    }

    @Test("Lyrics are timed from the start of their own section")
    func lyricTiming() {
        let timeline = TimelineCompiler.compile(fixtureSong())
        var lyrics: [(Double, String)] = []
        for timed in timeline.events {
            if case let .lyric(text, _) = timed.event {
                lyrics.append((timed.time, text))
            }
        }
        #expect(lyrics.count == 2)
        #expect(lyrics[0] == (0.0, "Hello"))
        #expect(lyrics[1] == (1.0, "there"))
    }

    @Test("Lyrics can be withheld, for charts with no licence to show them")
    func lyricsSuppressed() {
        let timeline = TimelineCompiler.compile(
            fixtureSong(),
            options: .init(includeLyrics: false)
        )
        let hasLyrics = timeline.events.contains {
            if case .lyric = $0.event { true } else { false }
        }
        #expect(!hasLyrics)
        #expect(!timeline.chordChanges.isEmpty, "the rest of the chart survives")
    }
}

@Suite("Strum scheduling")
struct StrumSchedulingTests {
    @Test("A four-beat pattern fills each bar exactly once")
    func patternTilesBar() {
        let timeline = TimelineCompiler.compile(
            fixtureSong(patternID: "old-faithful"),
            patterns: [:] // resolves from the built-in set
        )
        let strumTimes = times(of: timeline) { if case .strum = $0 { true } else { false } }

        // "D-DU-UDU" sounds on subdivisions 0, 2, 3, 5, 6, 7 of eight.
        let expectedFirstBar = [0.0, 1.0, 1.5, 2.5, 3.0, 3.5].map { $0 * 0.5 }
        #expect(Array(strumTimes.prefix(6)) == expectedFirstBar)
        #expect(strumTimes.count == 18, "six strums in each of three bars")
    }

    @Test("Rests emit no strum but still hold their place")
    func restsEmitNothing() {
        let timeline = TimelineCompiler.compile(
            fixtureSong(patternID: "all-down"),
            options: .default
        )
        let strumTimes = times(of: timeline) { if case .strum = $0 { true } else { false } }
        // "D-D-D-D-" sounds on beats 0, 1, 2, 3.
        #expect(Array(strumTimes.prefix(4)) == [0.0, 0.5, 1.0, 1.5])
    }

    @Test("A two-beat pattern repeats twice per bar")
    func shortPatternRepeats() throws {
        let pattern = try #require(
            StrummingPattern(id: "half", name: "Half", notation: "DUDU")
        )
        let timeline = TimelineCompiler.compile(
            fixtureSong(patternID: "half"),
            patterns: ["half": pattern]
        )
        let strumTimes = times(of: timeline) { if case .strum = $0 { true } else { false } }
        #expect(Array(strumTimes.prefix(8)) == [0.0, 0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75])
    }

    @Test("Accents survive into the timeline for the synthesiser to use")
    func accentsPreserved() {
        let timeline = TimelineCompiler.compile(fixtureSong(patternID: "old-faithful"))
        var accents: [Bool] = []
        for timed in timeline.events {
            if case let .strum(_, accent) = timed.event { accents.append(accent) }
        }
        #expect(accents.contains(true))
    }

    @Test("Strums can be suppressed for free-time practice")
    func strumsSuppressed() {
        let timeline = TimelineCompiler.compile(
            fixtureSong(patternID: "old-faithful"),
            options: .init(includeStrums: false)
        )
        let hasStrums = timeline.events.contains {
            if case .strum = $0.event { true } else { false }
        }
        #expect(!hasStrums)
    }

    @Test("A section with no pattern produces no strums")
    func noPatternNoStrums() {
        let timeline = TimelineCompiler.compile(fixtureSong(patternID: nil))
        let hasStrums = timeline.events.contains {
            if case .strum = $0.event { true } else { false }
        }
        #expect(!hasStrums)
    }
}

@Suite("Timeline queries")
struct TimelineQueryTests {
    @Test("Simultaneous events keep a fixed order")
    func deterministicOrdering() {
        let timeline = TimelineCompiler.compile(fixtureSong(patternID: "old-faithful"))
        let atZero = timeline.events.filter { $0.time == 0.0 }.map(\.event.sortRank)
        #expect(atZero == atZero.sorted(), "ties must resolve in a stable, declared order")

        // Specifically: the section opens, then the chord, then the beat, then the strum.
        guard case .sectionStart = timeline.events[0].event else {
            Issue.record("expected the section to open the timeline")
            return
        }
        guard case .chordChange = timeline.events[1].event else {
            Issue.record("expected the chord to be known before the beat lands")
            return
        }
    }

    @Test("Windowed lookup returns exactly the events inside the range")
    func windowedLookup() {
        let timeline = TimelineCompiler.compile(fixtureSong())
        let window = timeline.events(in: 2.0..<4.0)

        #expect(window.allSatisfy { $0.time >= 2.0 && $0.time < 4.0 })
        let manual = timeline.events.filter { $0.time >= 2.0 && $0.time < 4.0 }
        #expect(Array(window) == manual, "binary search must agree with a linear filter")
    }

    @Test("An empty window returns nothing rather than misbehaving")
    func emptyWindow() {
        let timeline = TimelineCompiler.compile(fixtureSong())
        #expect(timeline.events(in: 100.0..<200.0).isEmpty)
        #expect(timeline.events(in: 2.0..<2.0).isEmpty)
    }

    @Test("The sounding chord at a moment is the last one to have changed")
    func chordAtTime() {
        let timeline = TimelineCompiler.compile(fixtureSong())

        #expect(timeline.chord(at: 0.0)?.sounding.name() == "C")
        #expect(timeline.chord(at: 1.9)?.sounding.name() == "C")
        #expect(timeline.chord(at: 2.0)?.sounding.name() == "G")
        #expect(timeline.chord(at: 2.9)?.sounding.name() == "G")
        #expect(timeline.chord(at: 3.0)?.sounding.name() == "Am")
        #expect(timeline.chord(at: 5.0)?.sounding.name() == "F")
    }

    @Test("Before the first chord there is no chord")
    func chordBeforeStart() {
        let timeline = TimelineCompiler.compile(
            fixtureSong(),
            options: .init(countInBars: 1)
        )
        #expect(timeline.chord(at: 0.5) == nil, "nothing sounds during the count-in")
        #expect(timeline.chord(at: 2.0)?.sounding.name() == "C")
    }
}
