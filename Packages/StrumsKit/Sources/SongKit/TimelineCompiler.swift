import ChordKit
import Foundation

extension TimelineEvent {
    /// Tie-break order for events landing on the same instant.
    ///
    /// Fixed so that compilation is deterministic and golden tests stay stable:
    /// a section opens before the chord it starts on, the chord is known before
    /// the beat lands, and the strum that plays it comes after both.
    var sortRank: Int {
        switch self {
        case .sectionStart: 0
        case .chordChange: 1
        case .beat: 2
        case .strum: 3
        case .lyric: 4
        }
    }
}

/// Turns a chart into a `Timeline`.
///
/// Every playback-time decision — tempo, capo, count-in — is applied here,
/// once, so that downstream code never re-derives timing and never has the
/// chance to derive it differently.
public struct TimelineCompiler: Sendable {

    public struct Options: Sendable {
        /// Multiplier on the chart tempo. 0.6 practises at 60% speed.
        public var tempoScale: Double
        /// Overrides the chart's own capo when the player moves it.
        public var capoOverride: Int?
        public var includeStrums: Bool
        public var includeLyrics: Bool
        /// Bars of clicks before the song starts. Everything shifts later by
        /// this much, so a count-in cannot desynchronise the chart.
        public var countInBars: Int

        public init(
            tempoScale: Double = 1.0,
            capoOverride: Int? = nil,
            includeStrums: Bool = true,
            includeLyrics: Bool = true,
            countInBars: Int = 0
        ) {
            self.tempoScale = tempoScale
            self.capoOverride = capoOverride
            self.includeStrums = includeStrums
            self.includeLyrics = includeLyrics
            self.countInBars = countInBars
        }

        public static let `default` = Options()
    }

    public init() {}

    public static func compile(
        _ song: Song,
        patterns: [String: StrummingPattern] = [:],
        options: Options = .default
    ) -> Timeline {
        precondition(options.tempoScale > 0, "tempo scale must be positive")
        precondition(song.tempo > 0, "song tempo must be positive")

        let secondsPerBeat = 60.0 / (song.tempo * options.tempoScale)
        let beatsPerBar = Double(song.timeSignature.beatsPerBar)
        let capo = options.capoOverride ?? song.capo
        let leadInBeats = Double(options.countInBars) * beatsPerBar

        func time(atBeat beat: Double) -> TimeInterval {
            (leadInBeats + beat) * secondsPerBeat
        }

        var collected: [TimedEvent] = []

        // Count-in clicks occupy the lead-in, numbered negatively so the first
        // beat of the song is always beat 0 regardless of count-in length.
        if options.countInBars > 0 {
            let total = Int(leadInBeats)
            for offset in 0..<total {
                collected.append(
                    TimedEvent(
                        time: Double(offset) * secondsPerBeat,
                        event: .beat(
                            index: offset - total,
                            isDownbeat: offset % song.timeSignature.beatsPerBar == 0
                        )
                    )
                )
            }
        }

        var sectionStartBeat = 0.0
        var globalBeatIndex = 0

        for section in song.sections {
            collected.append(
                TimedEvent(
                    time: time(atBeat: sectionStartBeat),
                    event: .sectionStart(name: section.name, kind: section.kind)
                )
            )

            let pattern = section.strummingPatternID.flatMap { id in
                patterns[id] ?? StrummingPattern.builtIn(id: id)
            }

            for (barIndex, bar) in section.bars.enumerated() {
                let barStartBeat = sectionStartBeat + Double(barIndex) * beatsPerBar

                for beatInBar in 0..<song.timeSignature.beatsPerBar {
                    collected.append(
                        TimedEvent(
                            time: time(atBeat: barStartBeat + Double(beatInBar)),
                            event: .beat(index: globalBeatIndex, isDownbeat: beatInBar == 0)
                        )
                    )
                    globalBeatIndex += 1
                }

                for slot in bar.chords {
                    collected.append(
                        TimedEvent(
                            time: time(atBeat: barStartBeat + slot.startBeat),
                            event: .chordChange(
                                sounding: slot.chord,
                                shape: slot.chord.transposed(by: -capo)
                            )
                        )
                    )
                }

                if options.includeStrums, let pattern {
                    appendStrums(
                        of: pattern,
                        barStartBeat: barStartBeat,
                        beatsPerBar: beatsPerBar,
                        time: time,
                        into: &collected
                    )
                }
            }

            if options.includeLyrics {
                for word in section.lyrics {
                    collected.append(
                        TimedEvent(
                            time: time(atBeat: sectionStartBeat + word.beat),
                            event: .lyric(text: word.text, endsLine: word.endsLine)
                        )
                    )
                }
            }

            sectionStartBeat += Double(section.bars.count) * beatsPerBar
        }

        collected.sort {
            $0.time == $1.time
                ? $0.event.sortRank < $1.event.sortRank
                : $0.time < $1.time
        }

        return Timeline(
            events: collected,
            duration: time(atBeat: sectionStartBeat),
            secondsPerBeat: secondsPerBeat
        )
    }

    /// Tiles a strumming pattern across one bar.
    ///
    /// A pattern shorter than the bar repeats; one longer than the bar is
    /// truncated at the bar line. Rests advance the hand but emit nothing.
    private static func appendStrums(
        of pattern: StrummingPattern,
        barStartBeat: Double,
        beatsPerBar: Double,
        time: (Double) -> TimeInterval,
        into collected: inout [TimedEvent]
    ) {
        let cycle = pattern.beatsPerCycle
        guard cycle > 0 else { return }

        var cycleStart = 0.0
        while cycleStart < beatsPerBar {
            for (stepIndex, step) in pattern.steps.enumerated() {
                guard step.isSounded else { continue }
                let beatInBar = cycleStart + pattern.beatOffset(ofStep: stepIndex)
                guard beatInBar < beatsPerBar else { continue }
                collected.append(
                    TimedEvent(
                        time: time(barStartBeat + beatInBar),
                        event: .strum(direction: step.direction, accent: step.accent)
                    )
                )
            }
            cycleStart += cycle
        }
    }
}
