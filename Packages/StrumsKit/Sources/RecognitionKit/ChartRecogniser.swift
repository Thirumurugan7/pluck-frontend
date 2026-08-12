import ChordKit
import Foundation
import SongKit

/// Turns a recording into a chart.
///
/// Tempo first, because everything after is beat-synchronous; then chroma;
/// then a chord per beat; then those beats grouped into bars. The result is an
/// ordinary `Song`, indistinguishable downstream from one written by hand
/// except for its provenance — which is what lets the editor, the player and
/// the version store treat it the same way.
public struct ChartRecogniser: Sendable {

    /// How a beat sequence is divided into bars.
    public struct Meter: Sendable, Equatable {
        public let beatsPerBar: Int
        /// Beats to discard before the first bar line — a pickup.
        public let phase: Int
        /// Fraction of chord changes that land on a bar line.
        public let strength: Double

        public var timeSignature: TimeSignature {
            // Six beats to a bar is compound time, counted in eighths.
            beatsPerBar == 6 ? TimeSignature(beatsPerBar: 6, beatUnit: 8)
                             : TimeSignature(beatsPerBar: beatsPerBar)
        }
    }

    public struct Options: Sendable {
        /// Used when meter detection is off, or finds nothing convincing.
        public var timeSignature: TimeSignature
        /// Works the meter out from where chord changes fall rather than
        /// assuming four beats to a bar.
        public var detectsMeter: Bool
        /// Bars per section in the produced chart. Sections exist so a long
        /// song is navigable, not because structure has been detected.
        public var barsPerSection: Int
        public var stickiness: Double

        public init(
            timeSignature: TimeSignature = .fourFour,
            detectsMeter: Bool = true,
            barsPerSection: Int = 8,
            stickiness: Double = 0.08
        ) {
            self.timeSignature = timeSignature
            self.detectsMeter = detectsMeter
            self.barsPerSection = barsPerSection
            self.stickiness = stickiness
        }

        public static let `default` = Options()
    }

    public struct Result: Sendable {
        public let song: Song
        /// What the meter was taken to be, and how strongly the music agreed.
        public let meter: Meter
        public let bpm: Double
        /// Mean similarity across beats — a rough measure of how well the audio
        /// matched any chord at all. Low values mean a dense mix or no chords,
        /// and the chart should be presented as a starting point.
        public let confidence: Double
        public let beatCount: Int
        /// Seconds of audio before the first detected beat, so the player can
        /// line the chart up against the recording without being asked.
        public let leadIn: TimeInterval
    }

    public enum RecogniseError: Error, LocalizedError {
        case tooShort
        case noPulse

        public var errorDescription: String? {
            switch self {
            case .tooShort: "That recording is too short to analyse."
            case .noPulse: "No steady beat could be found in that recording."
            }
        }
    }

    public var options: Options

    public init(options: Options = .default) {
        self.options = options
    }

    public func recognise(
        samples: [Float],
        sampleRate: Double,
        title: String,
        artist: String,
        id: String = UUID().uuidString
    ) throws -> Result {
        guard samples.count > Int(sampleRate * 2) else { throw RecogniseError.tooShort }

        guard let tempo = TempoEstimator(sampleRate: sampleRate).estimate(samples) else {
            throw RecogniseError.noPulse
        }

        let extractor = ChromaExtractor(sampleRate: sampleRate)
        let chroma = extractor.chroma(of: samples)
        guard !chroma.frames.isEmpty else { throw RecogniseError.tooShort }

        let decoder = ChordDecoder(stickiness: options.stickiness)
        let perBeat = decoder.beatChroma(
            frames: chroma.frames,
            frameTimes: chroma.times,
            beats: tempo.beats
        )
        let perBeatBass = decoder.beatChroma(
            frames: chroma.bassFrames,
            frameTimes: chroma.times,
            beats: tempo.beats
        )
        let decoded = decoder.decode(beatChroma: perBeat, beatBass: perBeatBass)
        guard !decoded.isEmpty else { throw RecogniseError.tooShort }

        let chords = decoded.map(\.chord)
        let meter = options.detectsMeter
            ? Self.detectMeter(in: chords, fallback: options.timeSignature.beatsPerBar)
            : Meter(beatsPerBar: options.timeSignature.beatsPerBar, phase: 0, strength: 0)

        let song = assemble(
            chords,
            meter: meter,
            bpm: tempo.bpm,
            title: title,
            artist: artist,
            id: id
        )

        let confidence = decoded.reduce(0.0) { $0 + $1.confidence } / Double(decoded.count)

        // The chart starts at the first bar line rather than the first beat,
        // so the lead-in moves with it or the whole song sits a pickup early
        // against the recording.
        let firstBarBeat = min(meter.phase, max(0, tempo.beats.count - 1))

        return Result(
            song: song,
            meter: meter,
            bpm: tempo.bpm,
            confidence: confidence,
            beatCount: decoded.count,
            leadIn: tempo.beats.isEmpty ? 0 : tempo.beats[firstBarBeat]
        )
    }

    /// Works out how many beats make a bar, and where the first one starts.
    ///
    /// Assuming four is wrong often enough to matter: a song in 6/8 comes out
    /// with its bar lines lying across the chord changes rather than on them,
    /// which shows up in the chart as a progression that never lines up.
    /// Chord changes are the evidence — they fall on bar lines far more often
    /// than anywhere else, so the grouping that catches the most of them is
    /// almost always the real one.
    static func detectMeter(in chords: [Chord], fallback: Int) -> Meter {
        guard chords.count > 1 else {
            return Meter(beatsPerBar: fallback, phase: 0, strength: 0)
        }
        var changes: [Int] = []
        for index in 1..<chords.count where chords[index] != chords[index - 1] {
            changes.append(index)
        }
        guard changes.count >= 3 else {
            return Meter(beatsPerBar: fallback, phase: 0, strength: 0)
        }

        /// Best phase for a given grouping, and how much of the music agrees.
        func score(_ beatsPerBar: Int) -> Meter {
            var best = Meter(beatsPerBar: beatsPerBar, phase: 0, strength: 0)
            for phase in 0..<beatsPerBar {
                let onBarLine = changes.filter { ($0 - phase) % beatsPerBar == 0 }.count
                let strength = Double(onBarLine) / Double(changes.count)
                if strength > best.strength {
                    best = Meter(beatsPerBar: beatsPerBar, phase: phase, strength: strength)
                }
            }
            return best
        }

        // Candidates are ranked against each other rather than against a fixed
        // threshold. Decoded chords are never clean enough for an absolute cut
        // to separate a real 3 from a real 4 — both land around two thirds —
        // so what matters is which grouping explains the music best.
        //
        // Largest first, and ties go to the largest. Order is easy to get
        // backwards: changes falling every four beats also fall every two, so
        // a smaller grouping always ties, and tried first it would win
        // everything. The larger grouping is the more specific claim, and the
        // one a musician would make.
        var best = Meter(beatsPerBar: fallback, phase: 0, strength: 0)
        for beatsPerBar in [6, 4, 3, 2] {
            let candidate = score(beatsPerBar)
            if candidate.strength > best.strength {
                best = candidate
            }
        }

        // A weak winner is not evidence. On a dense recording the changes are
        // scattered enough that some grouping always edges ahead, and trusting
        // it produced a song in 2/4 that is plainly in four. Below this the
        // caller's default is the better answer.
        guard best.strength >= 0.6 else {
            return Meter(beatsPerBar: fallback, phase: 0, strength: best.strength)
        }

        // The phase is only acted on when the reading is strong. Discarding an
        // opening bar as a pickup that was never there shifts the entire chart
        // by a bar, which is far worse than simply starting at beat one — so a
        // middling phase is dropped while the grouping is kept.
        guard best.strength >= 0.85 else {
            return Meter(beatsPerBar: best.beatsPerBar, phase: 0, strength: best.strength)
        }
        return best
    }

    /// Groups a chord-per-beat sequence into bars and sections.
    func assemble(
        _ chordsPerBeat: [Chord],
        meter: Meter,
        bpm: Double,
        title: String,
        artist: String,
        id: String
    ) -> Song {
        let beatsPerBar = meter.beatsPerBar
        var bars: [Bar] = []

        // Discard the pickup, so bar one starts where the music's does.
        var index = min(meter.phase, chordsPerBeat.count)
        while index < chordsPerBeat.count {
            let end = min(index + beatsPerBar, chordsPerBeat.count)
            let barChords = Array(chordsPerBeat[index..<end])

            // Collapse repeats: a chord held for four beats is one slot, not
            // four identical ones the editor would make you fix separately.
            var slots: [ChordSlot] = []
            var beat = 0
            while beat < barChords.count {
                var length = 1
                while beat + length < barChords.count, barChords[beat + length] == barChords[beat] {
                    length += 1
                }
                slots.append(
                    ChordSlot(
                        chord: barChords[beat],
                        startBeat: Double(beat),
                        durationBeats: Double(length)
                    )
                )
                beat += length
            }

            // Short final bar: stretch the last slot so the bar is still full,
            // since a partial bar would compile to a gap.
            if barChords.count < beatsPerBar, var last = slots.last {
                last = ChordSlot(
                    chord: last.chord,
                    startBeat: last.startBeat,
                    durationBeats: Double(beatsPerBar) - last.startBeat
                )
                slots[slots.count - 1] = last
            }

            bars.append(Bar(chords: slots))
            index = end
        }

        var sections: [Section] = []
        var barIndex = 0
        var partNumber = 1
        while barIndex < bars.count {
            let end = min(barIndex + options.barsPerSection, bars.count)
            sections.append(
                Section(
                    name: "Part \(partNumber)",
                    kind: .verse,
                    bars: Array(bars[barIndex..<end]),
                    // No pattern is claimed: nothing here detected one, and
                    // inventing one would present a guess as instruction.
                    strummingPatternID: nil
                )
            )
            barIndex = end
            partNumber += 1
        }

        return Song(
            id: id,
            title: title,
            artist: artist,
            tempo: bpm,
            timeSignature: meter.timeSignature,
            capo: 0,
            sections: sections,
            provenance: .generated
        )
    }
}
