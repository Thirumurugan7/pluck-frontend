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

    public struct Options: Sendable {
        public var timeSignature: TimeSignature
        /// Bars per section in the produced chart. Sections exist so a long
        /// song is navigable, not because structure has been detected.
        public var barsPerSection: Int
        public var stickiness: Double

        public init(
            timeSignature: TimeSignature = .fourFour,
            barsPerSection: Int = 8,
            stickiness: Double = 0.08
        ) {
            self.timeSignature = timeSignature
            self.barsPerSection = barsPerSection
            self.stickiness = stickiness
        }

        public static let `default` = Options()
    }

    public struct Result: Sendable {
        public let song: Song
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

        let song = assemble(
            decoded.map(\.chord),
            bpm: tempo.bpm,
            title: title,
            artist: artist,
            id: id
        )

        let confidence = decoded.reduce(0.0) { $0 + $1.confidence } / Double(decoded.count)

        return Result(
            song: song,
            bpm: tempo.bpm,
            confidence: confidence,
            beatCount: decoded.count,
            leadIn: tempo.beats.first ?? 0
        )
    }

    /// Groups a chord-per-beat sequence into bars and sections.
    func assemble(
        _ chordsPerBeat: [Chord],
        bpm: Double,
        title: String,
        artist: String,
        id: String
    ) -> Song {
        let beatsPerBar = options.timeSignature.beatsPerBar
        var bars: [Bar] = []

        var index = 0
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
            timeSignature: options.timeSignature,
            capo: 0,
            sections: sections,
            provenance: .generated
        )
    }
}
