import Foundation
import AudioEngineKit
import Testing
@testable import ListenKit

private let sampleRate = 44_100.0

private func sine(frequency: Double, seconds: Double, amplitude: Float = 0.5) -> [Float] {
    let count = Int(seconds * sampleRate)
    return (0..<count).map { index in
        amplitude * Float(sin(2 * .pi * frequency * Double(index) / sampleRate))
    }
}

/// A tone with a stronger second harmonic than fundamental — the shape that
/// makes naive autocorrelation report an octave too high.
private func octaveTrap(fundamental: Double, seconds: Double) -> [Float] {
    let count = Int(seconds * sampleRate)
    return (0..<count).map { index in
        let time = Double(index) / sampleRate
        let first = 0.25 * sin(2 * .pi * fundamental * time)
        let second = 0.75 * sin(2 * .pi * fundamental * 2 * time)
        let third = 0.35 * sin(2 * .pi * fundamental * 3 * time)
        return Float(first + second + third)
    }
}

private func cents(_ measured: Double, _ reference: Double) -> Double {
    1_200 * log2(measured / reference)
}

@Suite("Pitch detection")
struct PitchDetectorTests {
    private var detector: PitchDetector { PitchDetector(sampleRate: sampleRate) }

    @Test(
        "Pure tones are measured accurately across the guitar's range",
        arguments: [82.41, 110.0, 146.83, 196.0, 246.94, 329.63, 440.0, 880.0]
    )
    func pureTones(frequency: Double) throws {
        let result = try #require(detector.detect(sine(frequency: frequency, seconds: 0.2)))
        #expect(
            abs(cents(result.frequency, frequency)) < 5,
            "measured \(result.frequency) Hz for \(frequency) Hz"
        )
        #expect(result.confidence > 0.9)
    }

    @Test("A dominant second harmonic does not fool it into reporting an octave up")
    func rejectsOctaveError() throws {
        // The specific failure YIN exists to prevent, and the reason a plain
        // autocorrelation tuner is unusable on a low E.
        let result = try #require(detector.detect(octaveTrap(fundamental: 82.41, seconds: 0.3)))
        #expect(
            abs(cents(result.frequency, 82.41)) < 15,
            "reported \(result.frequency) Hz — expected the 82.41 Hz fundamental"
        )
    }

    @Test("Silence produces no reading rather than a confident guess")
    func silence() {
        let quiet = [Float](repeating: 0, count: 4_096)
        #expect(detector.detect(quiet) == nil)

        let almostSilent = sine(frequency: 220, seconds: 0.1, amplitude: 0.0001)
        #expect(detector.detect(almostSilent) == nil)
    }

    @Test("Noise is reported with low confidence, not as a note")
    func noiseHasLowConfidence() {
        var generator = SystemRandomNumberGenerator()
        let noise = (0..<8_192).map { _ in Float.random(in: -0.5...0.5, using: &generator) }
        if let result = detector.detect(noise) {
            #expect(result.confidence < 0.9, "noise reported at confidence \(result.confidence)")
        }
    }

    @Test("Buffers too short to hold a period are refused")
    func tooShort() {
        #expect(detector.detect(sine(frequency: 82.41, seconds: 0.002)) == nil)
    }

    @Test("A synthesised guitar string reads at its true pitch")
    func realGuitarString() throws {
        // The detector meets the synthesiser: a plucked low E, harmonics and
        // decay included, not a laboratory sine.
        var voice = KarplusStrongVoice(frequency: 82.41, sampleRate: sampleRate)
        var buffer = [Float](repeating: 0, count: Int(0.5 * sampleRate))
        voice.render(into: &buffer, offset: 0, count: buffer.count)

        let steady = Array(buffer[2_000..<18_000])
        let result = try #require(detector.detect(steady))
        #expect(
            abs(cents(result.frequency, 82.41)) < 20,
            "measured \(result.frequency) Hz on a plucked low E"
        )
    }
}

@Suite("Tuner readings")
struct TunerTests {
    private var tuner: Tuner { Tuner() }

    @Test("Open strings map to the right string and read in tune")
    func openStrings() throws {
        for string in GuitarString.allCases {
            let reading = try #require(tuner.reading(for: string.frequency))
            #expect(reading.nearestString == string)
            #expect(reading.isInTune, "\(string.name) read \(reading.cents) cents off")
            #expect(reading.noteName == string.name)
        }
    }

    @Test("A flat string reads flat, a sharp string sharp")
    func direction() throws {
        let reference = GuitarString.a.frequency

        let flat = try #require(tuner.reading(for: reference * pow(2, -20.0 / 1_200)))
        #expect(flat.isFlat)
        #expect(!flat.isInTune)
        #expect(abs(flat.cents + 20) < 1)

        let sharp = try #require(tuner.reading(for: reference * pow(2, 20.0 / 1_200)))
        #expect(sharp.isSharp)
        #expect(abs(sharp.cents - 20) < 1)
    }

    @Test("Small errors still count as in tune")
    func tolerance() throws {
        let reference = GuitarString.d.frequency
        let slightlyOff = try #require(tuner.reading(for: reference * pow(2, 3.0 / 1_200)))
        #expect(slightlyOff.isInTune)
    }

    @Test("A pitch outside the open-string range is named but not attributed")
    func offStringPitch() throws {
        // A4, five semitones above the highest open string. Note that the open
        // strings are close enough together that almost anything *between* the
        // low and high E belongs to some string — which is what a guitar tuner
        // should do. Only pitches beyond either end are left unattributed.
        let reading = try #require(tuner.reading(for: 440.0))
        #expect(reading.noteName == "A")
        #expect(reading.nearestString == nil)
    }

    @Test("A note between two strings is attributed to the nearer one")
    func betweenStrings() throws {
        // C4 is a semitone above the open B string, so it belongs to B — a
        // player tuning a sharp B string needs to see B, not a chromatic C.
        let reading = try #require(tuner.reading(for: 261.63))
        #expect(reading.noteName == "C")
        #expect(reading.nearestString == .b)

        // Chromatically this is a perfectly in-tune C. Relative to the B string
        // it is a semitone sharp, and that is the number the player acts on.
        #expect(abs(reading.cents) < 5)
        #expect(abs((reading.centsFromString ?? 0) - 100) < 5)
    }

    @Test("A string in tune reads zero against both references")
    func stringRelativeAgreesWhenInTune() throws {
        let reading = try #require(tuner.reading(for: GuitarString.g.frequency))
        #expect(abs(reading.cents) < 1)
        #expect(abs(reading.centsFromString ?? 99) < 1)
    }

    @Test("The two E strings are told apart by octave, not by name")
    func bothEStrings() throws {
        let low = try #require(tuner.reading(for: GuitarString.lowE.frequency))
        let high = try #require(tuner.reading(for: GuitarString.highE.frequency))

        #expect(low.nearestString == .lowE)
        #expect(high.nearestString == .highE)
        #expect(low.noteName == high.noteName)
        #expect(high.midiNote - low.midiNote == 24)
    }
}

@Suite("Reading smoother")
struct ReadingSmootherTests {
    @Test("A steady note produces a steady reading")
    func steady() {
        var smoother = ReadingSmoother(capacity: 5)
        var last = 0.0
        for _ in 0..<10 {
            last = smoother.add(110.0)
        }
        #expect(last == 110.0)
    }

    @Test("A single octave outlier does not move the needle")
    func rejectsOutlier() {
        // The exact failure a mean would let through: one frame reading double
        // would drag the display up by ten percent.
        var smoother = ReadingSmoother(capacity: 5)
        for _ in 0..<4 { _ = smoother.add(110.0) }
        let withOutlier = smoother.add(220.0)
        #expect(withOutlier == 110.0)
    }

    @Test("It reports when it has enough history to be trusted")
    func warmUp() {
        var smoother = ReadingSmoother(capacity: 3)
        #expect(!smoother.isWarm)
        _ = smoother.add(100)
        _ = smoother.add(101)
        #expect(!smoother.isWarm)
        _ = smoother.add(102)
        #expect(smoother.isWarm)
    }
}
