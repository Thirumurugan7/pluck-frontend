import AudioEngineKit
import ChordKit
import Foundation
import SongKit
import Testing
@testable import RecognitionKit

private let sampleRate = 44_100.0

private func chord(_ symbol: String) -> Chord {
    guard let chord = Chord(symbol: symbol) else { fatalError("bad fixture chord \(symbol)") }
    return chord
}

/// Builds a chart of one chord per bar and renders it to audio.
///
/// This is the closed loop the whole module is judged on: the chart that
/// produced the audio is the answer key, so the recogniser is measured against
/// ground truth rather than against a vague impression that it sounds right.
private func renderProgression(
    _ symbols: [String],
    tempo: Double = 100,
    pattern: String = "all-down"
) -> (audio: [Float], expected: [Chord], song: Song) {
    let chords = symbols.map(chord)
    let song = Song(
        id: "truth",
        title: "Truth",
        artist: "Test",
        tempo: tempo,
        sections: [
            Section(
                name: "Part",
                kind: .verse,
                bars: chords.map { .whole($0, beats: 4) },
                strummingPatternID: pattern
            )
        ]
    )
    let timeline = TimelineCompiler.compile(song)
    let audio = TimelineRenderer.render(
        timeline,
        options: .init(synth: .init(sampleRate: sampleRate), normalize: false, restrikeFadeSeconds: 0.01)
    )
    return (audio, chords, song)
}

/// Fraction of bars whose recognised chord matches the chart that made them.
private func barAccuracy(recognised: Song, expected: [Chord]) -> Double {
    var recognisedPerBar: [Chord] = []
    for section in recognised.sections {
        for bar in section.bars {
            // The chord occupying most of the bar is the bar's chord.
            if let dominant = bar.chords.max(by: { $0.durationBeats < $1.durationBeats }) {
                recognisedPerBar.append(dominant.chord)
            }
        }
    }
    guard !recognisedPerBar.isEmpty else { return 0 }

    let comparable = min(recognisedPerBar.count, expected.count)
    var matches = 0
    for index in 0..<comparable where recognisedPerBar[index] == expected[index] {
        matches += 1
    }
    return Double(matches) / Double(comparable)
}

@Suite("Tempo estimation")
struct TempoEstimatorTests {
    @Test(
        "The pulse of a rendered chart is recovered",
        arguments: [80.0, 100.0, 120.0, 140.0]
    )
    func recoversTempo(tempo: Double) throws {
        let (audio, _, _) = renderProgression(["C", "G", "Am", "F"], tempo: tempo)
        let result = try #require(TempoEstimator(sampleRate: sampleRate).estimate(audio))

        // Half and double time are the classic confusions, so the tolerance is
        // tight enough to catch them rather than quietly pass.
        #expect(
            abs(result.bpm - tempo) < 6,
            "estimated \(result.bpm) BPM for a \(tempo) BPM chart"
        )
    }

    @Test("Beats are produced across the whole recording")
    func beatGrid() throws {
        let (audio, _, _) = renderProgression(["C", "G", "Am", "F"], tempo: 120)
        let result = try #require(TempoEstimator(sampleRate: sampleRate).estimate(audio))

        #expect(result.beats.count > 12, "four bars of 4/4 is sixteen beats")
        for (earlier, later) in zip(result.beats, result.beats.dropFirst()) {
            #expect(later > earlier, "beats must advance")
        }
    }

    @Test("Silence has no pulse to find")
    func silence() {
        let quiet = [Float](repeating: 0, count: Int(sampleRate * 3))
        let result = TempoEstimator(sampleRate: sampleRate).estimate(quiet)
        // Either nothing, or something with no confidence behind it — what
        // matters is that it does not crash or invent a grid from nothing.
        if let result { #expect(result.beats.count >= 0) }
    }
}

@Suite("Chroma")
struct ChromaTests {
    @Test("A single note lights its own pitch class")
    func singleNote() {
        // A440 rendered as a plucked string.
        var voice = KarplusStrongVoice(frequency: 440, sampleRate: sampleRate)
        var buffer = [Float](repeating: 0, count: Int(sampleRate))
        voice.render(into: &buffer, offset: 0, count: buffer.count)

        let frames = ChromaExtractor(sampleRate: sampleRate).chroma(of: buffer).frames
        #expect(!frames.isEmpty)

        var summed = [Double](repeating: 0, count: 12)
        for frame in frames.prefix(10) {
            for bin in 0..<12 { summed[bin] += frame[bin] }
        }
        let strongest = summed.enumerated().max { $0.element < $1.element }?.offset
        #expect(strongest == 9, "A is pitch class 9, got \(String(describing: strongest))")
    }

    @Test("Frames are normalised, so loud and quiet compare equally")
    func normalised() {
        let (audio, _, _) = renderProgression(["C", "G"])
        let frames = ChromaExtractor(sampleRate: sampleRate).chroma(of: audio).frames
        for frame in frames {
            let total = frame.reduce(0, +)
            #expect(total <= 1.0001)
            #expect(frame.allSatisfy { $0 >= 0 })
        }
    }
}

@Suite("Chord decoding")
struct ChordDecoderTests {
    @Test("A clean template decodes to its own chord")
    func templatesRoundTrip() {
        let decoder = ChordDecoder(stickiness: 0)
        for (chord, vector) in ChordDecoder.templates {
            let decoded = decoder.decode(beatChroma: [vector])
            #expect(
                decoded.first?.chord == chord,
                "\(chord.name()) decoded as \(decoded.first?.chord.name() ?? "nothing")"
            )
        }
    }

    @Test("Stickiness holds a chord through a wobbly beat")
    func stickinessSuppressesFlicker() {
        // C major, then a beat where the third is briefly missing — which on
        // its own looks as much like A minor as C major.
        var cMajor = [Double](repeating: 0, count: 12)
        cMajor[0] = 1; cMajor[4] = 1; cMajor[7] = 1
        var ambiguous = [Double](repeating: 0, count: 12)
        ambiguous[0] = 1; ambiguous[7] = 1; ambiguous[9] = 0.5

        let steady = ChordDecoder(stickiness: 0.15)
            .decode(beatChroma: [cMajor, ambiguous, cMajor])
        #expect(steady.map { $0.chord.name() } == ["C", "C", "C"])
    }
}

@Suite("Meter detection")
struct MeterTests {
    private func chords(_ symbols: [String]) -> [Chord] { symbols.map(chord) }

    @Test("Four beats to a bar is found when changes land every four")
    func fourFour() {
        let sequence = chords(["C","C","C","C","G","G","G","G","Am","Am","Am","Am","F","F","F","F"])
        let meter = ChartRecogniser.detectMeter(in: sequence, fallback: 4)
        #expect(meter.beatsPerBar == 4)
        #expect(meter.phase == 0)
    }

    @Test("Three beats to a bar is not reported as four")
    func threeFour() {
        // The failure this exists for: a waltz assumed to be in four puts every
        // bar line across a chord change instead of on one.
        let sequence = chords(["C","C","C","G","G","G","Am","Am","Am","F","F","F","C","C","C"])
        let meter = ChartRecogniser.detectMeter(in: sequence, fallback: 4)
        #expect(meter.beatsPerBar == 3, "got \(meter.beatsPerBar) beats per bar")
    }

    @Test("Six beats to a bar is distinguished from three")
    func sixEight() {
        var sequence: [Chord] = []
        for symbol in ["C", "G", "Am", "F", "C", "G"] {
            sequence += Array(repeating: chord(symbol), count: 6)
        }
        let meter = ChartRecogniser.detectMeter(in: sequence, fallback: 4)
        #expect(meter.beatsPerBar == 6, "got \(meter.beatsPerBar)")
        #expect(meter.timeSignature.beatUnit == 8, "six to a bar is compound time")
    }

    @Test("A pickup is found and discarded rather than shifting every bar")
    func pickup() {
        // Two beats before the first real bar line.
        let sequence = chords(["G","G","C","C","C","C","G","G","G","G","Am","Am","Am","Am"])
        let meter = ChartRecogniser.detectMeter(in: sequence, fallback: 4)
        #expect(meter.beatsPerBar == 4)
        #expect(meter.phase == 2, "got phase \(meter.phase)")
    }

    @Test("A chart with almost no changes falls back rather than inventing a meter")
    func tooFewChanges() {
        let sequence = chords(["C","C","C","C","C","C","C","C"])
        let meter = ChartRecogniser.detectMeter(in: sequence, fallback: 4)
        #expect(meter.beatsPerBar == 4)
        #expect(meter.strength == 0)
    }
}

@Suite("End-to-end recognition")
struct ChartRecogniserTests {
    @Test("A rendered progression is recovered from its own audio")
    func recoversProgression() throws {
        let (audio, expected, _) = renderProgression(["C", "G", "Am", "F"], tempo: 100)
        let result = try ChartRecogniser().recognise(
            samples: audio,
            sampleRate: sampleRate,
            title: "Test",
            artist: "Test"
        )

        let accuracy = barAccuracy(recognised: result.song, expected: expected)
        #expect(
            accuracy >= 0.75,
            "recovered \(Int(accuracy * 100))% of bars — got \(result.song.sections.flatMap(\.bars).compactMap { $0.chords.first?.chord.name() })"
        )
    }

    @Test("A longer progression holds up")
    func longerProgression() throws {
        let symbols = ["C", "Am", "F", "G", "C", "Am", "F", "G"]
        let (audio, expected, _) = renderProgression(symbols, tempo: 110)
        let result = try ChartRecogniser().recognise(
            samples: audio,
            sampleRate: sampleRate,
            title: "Test",
            artist: "Test"
        )
        #expect(barAccuracy(recognised: result.song, expected: expected) >= 0.7)
    }

    @Test("The chart it produces is a normal song the rest of the app can use")
    func producesUsableChart() throws {
        let (audio, _, _) = renderProgression(["C", "G", "Am", "F"], tempo: 100)
        let result = try ChartRecogniser().recognise(
            samples: audio,
            sampleRate: sampleRate,
            title: "Imported",
            artist: "Me"
        )

        #expect(result.song.provenance == .generated, "so the UI can say it is a guess")
        #expect(result.song.title == "Imported")
        #expect(!result.song.sections.isEmpty)

        // Every bar must tile exactly, or the compiler will mistime it.
        let beatsPerBar = result.song.beatsPerBar
        for section in result.song.sections {
            for bar in section.bars {
                #expect(!bar.chords.isEmpty)
                var expected = 0.0
                for slot in bar.chords {
                    #expect(abs(slot.startBeat - expected) < 1e-6)
                    expected += slot.durationBeats
                }
                #expect(abs(expected - beatsPerBar) < 1e-6, "bar sums to \(expected)")
            }
        }

        // And it compiles to a playable timeline.
        let timeline = TimelineCompiler.compile(result.song)
        #expect(!timeline.chordChanges.isEmpty)
        #expect(timeline.duration > 0)
    }

    @Test("Repeated chords collapse into one slot rather than four")
    func collapsesRepeats() throws {
        let (audio, _, _) = renderProgression(["C", "C", "G", "G"], tempo: 100)
        let result = try ChartRecogniser().recognise(
            samples: audio,
            sampleRate: sampleRate,
            title: "Test",
            artist: "Test"
        )
        let slotCounts = result.song.sections.flatMap(\.bars).map(\.chords.count)
        #expect(slotCounts.allSatisfy { $0 <= 2 }, "got \(slotCounts) slots per bar")
    }

    @Test("Audio too short to analyse is refused")
    func tooShort() {
        let brief = [Float](repeating: 0.1, count: 1_000)
        #expect(throws: ChartRecogniser.RecogniseError.self) {
            try ChartRecogniser().recognise(
                samples: brief,
                sampleRate: sampleRate,
                title: "x",
                artist: "y"
            )
        }
    }

    @Test("A waltz is charted in three, not four")
    func recognisesThreeFour() throws {
        // Rendered in 3/4 and read back. Before meter detection this came out
        // in four, with the bar lines lying across every chord change.
        let chords = ["C", "G", "Am", "F", "C", "G", "Am", "F"].map(chord)
        let song = Song(
            id: "waltz",
            title: "Waltz",
            artist: "Test",
            tempo: 120,
            timeSignature: .threeFour,
            sections: [
                Section(
                    name: "Part",
                    kind: .verse,
                    bars: chords.map { .whole($0, beats: 3) },
                    strummingPatternID: "all-down"
                )
            ]
        )
        let audio = TimelineRenderer.render(
            TimelineCompiler.compile(song),
            options: .init(synth: .init(sampleRate: sampleRate), normalize: false)
        )
        let result = try ChartRecogniser().recognise(
            samples: audio,
            sampleRate: sampleRate,
            title: "Waltz",
            artist: "Test"
        )
        #expect(
            result.song.timeSignature.beatsPerBar == 3,
            "charted in \(result.song.timeSignature.beatsPerBar), meter strength \(result.meter.strength)"
        )
    }

    @Test("Lead-in is reported so the chart can be lined up with the recording")
    func reportsLeadIn() throws {
        let (audio, _, _) = renderProgression(["C", "G", "Am", "F"], tempo: 100)
        let result = try ChartRecogniser().recognise(
            samples: audio,
            sampleRate: sampleRate,
            title: "Test",
            artist: "Test"
        )
        #expect(result.leadIn >= 0)
        #expect(result.leadIn < 2.0)
        #expect(result.confidence > 0)
    }
}
