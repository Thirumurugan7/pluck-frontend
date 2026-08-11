import ChordKit
import SongKit
import Testing
@testable import AudioEngineKit

private let sampleRate = 44_100.0

private func renderVoice(_ voice: consuming KarplusStrongVoice, seconds: Double) -> [Float] {
    var buffer = [Float](repeating: 0, count: Int(seconds * sampleRate))
    var local = voice
    local.render(into: &buffer, offset: 0, count: buffer.count)
    return buffer
}

@Suite("Karplus-Strong strings")
struct KarplusStrongTests {
    @Test("MIDI notes map to standard frequencies")
    func midiToFrequency() {
        #expect(abs(frequency(forMIDINote: 69) - 440.0) < 1e-9)
        #expect(abs(frequency(forMIDINote: 57) - 220.0) < 1e-9)
        #expect(abs(frequency(forMIDINote: 40) - 82.4069) < 0.001) // low E
        #expect(abs(frequency(forMIDINote: 64) - 329.6276) < 0.001) // high E
    }

    @Test(
        "A plucked string sounds at the pitch it was asked for",
        arguments: [40, 45, 50, 55, 59, 64, 76]
    )
    func pitchAccuracy(midiNote: Int) throws {
        let target = frequency(forMIDINote: midiNote)
        let samples = renderVoice(
            KarplusStrongVoice(frequency: target, sampleRate: sampleRate),
            seconds: 0.5
        )
        // Skip the initial noise burst, which has not yet settled into a pitch.
        let steady = Array(samples[2_000..<20_000])
        let measured = try #require(
            SignalAnalysis.estimateFrequency(steady, sampleRate: sampleRate),
            "no pitch detected for MIDI \(midiNote)"
        )

        let error = abs(SignalAnalysis.cents(measured, target))
        #expect(error < 12, "MIDI \(midiNote): measured \(measured) Hz vs \(target) Hz — \(error) cents off")
    }

    @Test("Fractional delay compensation keeps high strings in tune")
    func highStringsNotFlat() throws {
        // Without correcting for the averaging filter's half-sample delay,
        // high notes render measurably flat. This is the regression guard.
        let target = frequency(forMIDINote: 76) // E5
        let samples = renderVoice(
            KarplusStrongVoice(frequency: target, sampleRate: sampleRate),
            seconds: 0.4
        )
        let measured = try #require(
            SignalAnalysis.estimateFrequency(Array(samples[2_000..<16_000]), sampleRate: sampleRate)
        )
        #expect(SignalAnalysis.cents(measured, target) > -15, "string renders flat")
    }

    @Test("A string decays instead of ringing forever")
    func decay() {
        let samples = renderVoice(
            KarplusStrongVoice(frequency: 220, sampleRate: sampleRate, decaySeconds: 1.0),
            seconds: 2.0
        )
        let early = SignalAnalysis.rms(samples, atTime: 0.05, windowSeconds: 0.1, sampleRate: sampleRate)
        let late = SignalAnalysis.rms(samples, atTime: 0.9, windowSeconds: 0.1, sampleRate: sampleRate)

        #expect(early > 0.01, "the pluck should be audible")
        #expect(late < early * 0.2, "the string should have faded substantially")
    }

    @Test("Output stays finite and within range")
    func numericalSanity() {
        let samples = renderVoice(
            KarplusStrongVoice(frequency: 82.4, sampleRate: sampleRate, amplitude: 0.9),
            seconds: 1.0
        )
        #expect(SignalAnalysis.allFinite(samples))
        #expect(SignalAnalysis.peak(samples) <= 1.0)
    }

    @Test("The same seed renders identical audio")
    func deterministic() {
        let first = renderVoice(
            KarplusStrongVoice(frequency: 196, sampleRate: sampleRate, seed: 42),
            seconds: 0.2
        )
        let second = renderVoice(
            KarplusStrongVoice(frequency: 196, sampleRate: sampleRate, seed: 42),
            seconds: 0.2
        )
        #expect(first == second)
    }

    @Test("Different seeds render different audio at the same pitch")
    func seedVariation() throws {
        let first = renderVoice(
            KarplusStrongVoice(frequency: 196, sampleRate: sampleRate, seed: 1),
            seconds: 0.3
        )
        let second = renderVoice(
            KarplusStrongVoice(frequency: 196, sampleRate: sampleRate, seed: 2),
            seconds: 0.3
        )
        #expect(first != second, "seeds should vary the excitation")

        // But both must still be the same note.
        let a = try #require(SignalAnalysis.estimateFrequency(Array(first[2_000...]), sampleRate: sampleRate))
        let b = try #require(SignalAnalysis.estimateFrequency(Array(second[2_000...]), sampleRate: sampleRate))
        #expect(abs(SignalAnalysis.cents(a, b)) < 12)
    }

    @Test("A fade-out ramps a ringing string to silence rather than cutting it")
    func fadeOutRamp() {
        // How a string is stopped when the pick strikes it again. Ending a
        // ringing string abruptly leaves a step in the waveform, which clicks.
        var voice = KarplusStrongVoice(frequency: 196, sampleRate: sampleRate)
        var buffer = [Float](repeating: 0, count: 8_000)
        let fade = 400
        voice.render(into: &buffer, offset: 0, count: 4_000, fadeOutOverLast: fade)

        let beforeFade = SignalAnalysis.rms(buffer[(4_000 - fade - 400)..<(4_000 - fade)])
        let lastSamples = SignalAnalysis.rms(buffer[(4_000 - 20)..<4_000])

        #expect(beforeFade > 0.005, "the string should still be ringing before the fade")
        #expect(lastSamples < beforeFade * 0.15, "the fade should have brought it near silence")
        #expect(abs(buffer[3_999]) < 0.01, "the final sample should sit close to zero")
        #expect(buffer[4_000...].allSatisfy { $0 == 0 }, "nothing may be written past the span")
    }

    @Test("A quieter string produces a quieter signal")
    func amplitudeScales() {
        let loud = renderVoice(
            KarplusStrongVoice(frequency: 220, sampleRate: sampleRate, amplitude: 0.8),
            seconds: 0.3
        )
        let quiet = renderVoice(
            KarplusStrongVoice(frequency: 220, sampleRate: sampleRate, amplitude: 0.2),
            seconds: 0.3
        )
        #expect(SignalAnalysis.peak(loud) > SignalAnalysis.peak(quiet) * 2)
    }
}

@Suite("Strum shaping")
struct StrumSynthTests {
    private var cMajor: Voicing {
        Voicing([-1, 3, 2, 0, 1, 0])
    }

    @Test("A downstroke crosses the strings low to high")
    func downstrokeOrder() {
        let voices = StrumSynth.voices(for: cMajor, direction: .down, accent: false)
        #expect(voices.count == 5, "C major sounds five strings")

        let offsets = voices.map(\.sampleOffset)
        #expect(offsets == offsets.sorted(), "each string is reached after the last")
        #expect(offsets[0] == 0)
        #expect(offsets.last! > 0, "the strum must be spread in time, not simultaneous")
    }

    @Test("An upstroke is faster and catches fewer strings")
    func upstroke() {
        let down = StrumSynth.voices(for: cMajor, direction: .down, accent: false)
        let up = StrumSynth.voices(for: cMajor, direction: .up, accent: false)

        #expect(up.count < down.count, "an upstroke usually misses the bass strings")
        #expect(up.last!.sampleOffset < down.last!.sampleOffset, "upstrokes are quicker")
    }

    @Test("A rest makes no sound at all")
    func restIsSilent() {
        #expect(StrumSynth.voices(for: cMajor, direction: .rest, accent: false).isEmpty)
    }

    @Test("A fully muted shape produces nothing")
    func allStringsMuted() {
        let silent = Voicing([-1, -1, -1, -1, -1, -1])
        #expect(StrumSynth.voices(for: silent, direction: .down, accent: false).isEmpty)
    }

    @Test("A chuck is short and dark next to a rung strum")
    func mutedChuckDecaysFast() {
        func energyTail(_ direction: StrumDirection) -> Double {
            var buffer = [Float](repeating: 0, count: Int(sampleRate))
            for scheduled in StrumSynth.voices(for: cMajor, direction: direction, accent: false) {
                var voice = scheduled.voice
                voice.render(
                    into: &buffer,
                    offset: scheduled.sampleOffset,
                    count: buffer.count - scheduled.sampleOffset
                )
            }
            return SignalAnalysis.rms(buffer, atTime: 0.4, windowSeconds: 0.2, sampleRate: sampleRate)
        }

        #expect(energyTail(.mute) < energyTail(.down) * 0.1)
    }

    @Test("Accented strums hit harder")
    func accentIsLouder() {
        func peak(accent: Bool) -> Float {
            var buffer = [Float](repeating: 0, count: Int(sampleRate / 2))
            for scheduled in StrumSynth.voices(for: cMajor, direction: .down, accent: accent) {
                var voice = scheduled.voice
                voice.render(
                    into: &buffer,
                    offset: scheduled.sampleOffset,
                    count: buffer.count - scheduled.sampleOffset
                )
            }
            return SignalAnalysis.peak(buffer)
        }
        #expect(peak(accent: true) > peak(accent: false))
    }

    @Test("The lowest sounding string carries the strum's bass note")
    func bassNoteIsCorrect() throws {
        // C major here mutes the low E, so the first string reached is A/3 = C.
        let voices = StrumSynth.voices(for: cMajor, direction: .down, accent: false)
        var buffer = [Float](repeating: 0, count: Int(sampleRate / 2))
        var first = voices[0].voice
        first.render(into: &buffer, offset: 0, count: buffer.count)

        let measured = try #require(
            SignalAnalysis.estimateFrequency(Array(buffer[1_000..<16_000]), sampleRate: sampleRate)
        )
        let expected = frequency(forMIDINote: 48) // C3
        #expect(abs(SignalAnalysis.cents(measured, expected)) < 15)
    }
}
