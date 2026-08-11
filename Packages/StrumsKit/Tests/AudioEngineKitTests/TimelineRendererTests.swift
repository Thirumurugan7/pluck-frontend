import ChordKit
import SongKit
import Testing
@testable import AudioEngineKit

private let sampleRate = 44_100.0

private func chord(_ symbol: String) -> Chord {
    guard let chord = Chord(symbol: symbol) else {
        fatalError("unparseable fixture chord: \(symbol)")
    }
    return chord
}

/// Two bars at 120 BPM: | C | G |. One beat is 0.5 s, one bar 2 s.
private func fixtureSong(patternID: String? = "all-down") -> Song {
    Song(
        id: "render-fixture",
        title: "Render Fixture",
        artist: "Test",
        tempo: 120,
        sections: [
            Section(
                name: "Verse",
                kind: .verse,
                bars: [
                    .whole(chord("C"), beats: 4),
                    .whole(chord("G"), beats: 4),
                ],
                strummingPatternID: patternID
            )
        ]
    )
}

@Suite("Offline timeline rendering")
struct TimelineRendererTests {
    @Test("The buffer covers the song plus a tail for the last strum to ring")
    func bufferLength() {
        let timeline = TimelineCompiler.compile(fixtureSong())
        let audio = TimelineRenderer.render(
            timeline,
            options: .init(tailSeconds: 2.0)
        )
        #expect(audio.count == Int((timeline.duration + 2.0) * sampleRate))
    }

    @Test("Sound appears where the timeline says a strum happens")
    func strumsProduceSound() {
        let timeline = TimelineCompiler.compile(fixtureSong())
        let audio = TimelineRenderer.render(timeline)

        // "D-D-D-D-" sounds on every beat: 0.0, 0.5, 1.0, 1.5, ...
        for beat in 0..<8 {
            let time = Double(beat) * 0.5
            let energy = SignalAnalysis.rms(
                audio,
                atTime: time,
                windowSeconds: 0.05,
                sampleRate: sampleRate
            )
            #expect(energy > 0.005, "no strum audible at \(time)s")
        }
    }

    @Test("A chart with no strumming pattern renders silence")
    func noPatternIsSilent() {
        let timeline = TimelineCompiler.compile(fixtureSong(patternID: nil))
        let audio = TimelineRenderer.render(timeline)
        #expect(SignalAnalysis.peak(audio) == 0)
    }

    @Test("Nothing sounds during a count-in unless the click is on")
    func countInIsSilentWithoutClick() {
        let timeline = TimelineCompiler.compile(
            fixtureSong(),
            options: .init(countInBars: 1)
        )
        let silent = TimelineRenderer.render(timeline, options: .init(includeClick: false))
        let clicked = TimelineRenderer.render(timeline, options: .init(includeClick: true))

        // The count-in occupies the first two seconds.
        let quietEnergy = SignalAnalysis.rms(
            silent, atTime: 0.0, windowSeconds: 1.9, sampleRate: sampleRate
        )
        let clickEnergy = SignalAnalysis.rms(
            clicked, atTime: 0.0, windowSeconds: 1.9, sampleRate: sampleRate
        )

        #expect(quietEnergy == 0, "the guitar must not sound during the count-in")
        #expect(clickEnergy > 0.001, "the click should be audible during the count-in")
    }

    @Test("The click lands on beats, not between them")
    func clickTiming() {
        let timeline = TimelineCompiler.compile(fixtureSong(patternID: nil))
        let audio = TimelineRenderer.render(timeline, options: .init(includeClick: true))

        for beat in 0..<8 {
            let onBeat = SignalAnalysis.rms(
                audio, atTime: Double(beat) * 0.5, windowSeconds: 0.03, sampleRate: sampleRate
            )
            let offBeat = SignalAnalysis.rms(
                audio, atTime: Double(beat) * 0.5 + 0.25, windowSeconds: 0.03, sampleRate: sampleRate
            )
            #expect(onBeat > offBeat * 5, "click at beat \(beat) is not sharply placed")
        }
    }

    @Test("Chord changes change what is heard")
    func chordChangeAudible() throws {
        let timeline = TimelineCompiler.compile(fixtureSong())
        let audio = TimelineRenderer.render(timeline, options: .init(normalize: false))

        // First bar is C (bass C3), second is G (bass G2). Measure just after
        // each downbeat, before the next strum muddies the window.
        let cWindow = Array(audio[Int(0.02 * sampleRate)..<Int(0.40 * sampleRate)])
        let gWindow = Array(audio[Int(2.02 * sampleRate)..<Int(2.40 * sampleRate)])

        let cPitch = try #require(
            SignalAnalysis.estimateFrequency(cWindow, sampleRate: sampleRate, minHz: 70, maxHz: 400)
        )
        let gPitch = try #require(
            SignalAnalysis.estimateFrequency(gWindow, sampleRate: sampleRate, minHz: 70, maxHz: 400)
        )

        #expect(
            abs(SignalAnalysis.cents(cPitch, gPitch)) > 100,
            "C and G bars measured the same pitch (\(cPitch) vs \(gPitch) Hz)"
        )
    }

    @Test("Capo changes the fretted shape and therefore the sound")
    func capoChangesAudio() {
        let timeline = TimelineCompiler.compile(fixtureSong())
        let capoed = TimelineCompiler.compile(
            fixtureSong(),
            options: .init(capoOverride: 3)
        )
        let plain = TimelineRenderer.render(timeline, options: .init(normalize: false))
        let shifted = TimelineRenderer.render(capoed, options: .init(normalize: false))

        #expect(plain != shifted, "a capo must change the rendered shapes")
        #expect(plain.count == shifted.count, "and must not change the timing")
    }

    @Test("Normalisation keeps the mix inside full scale")
    func normalisation() {
        let timeline = TimelineCompiler.compile(fixtureSong(patternID: "down-up"))
        let loud = StrumSynth.Settings(amplitude: 0.9, accentAmplitude: 1.0)
        let audio = TimelineRenderer.render(
            timeline,
            options: .init(synth: loud, normalize: true)
        )
        #expect(SignalAnalysis.peak(audio) <= 1.0)
        #expect(SignalAnalysis.allFinite(audio))
    }

    @Test("Rendering is reproducible")
    func deterministic() {
        let timeline = TimelineCompiler.compile(fixtureSong())
        #expect(TimelineRenderer.render(timeline) == TimelineRenderer.render(timeline))
    }

    @Test("Successive strums on one chord are not identical copies")
    func strumsVary() {
        let timeline = TimelineCompiler.compile(fixtureSong())
        let audio = TimelineRenderer.render(timeline, options: .init(normalize: false))

        // Two consecutive beats in the same bar, same chord, same direction.
        let first = Array(audio[Int(0.0 * sampleRate)..<Int(0.2 * sampleRate)])
        let second = Array(audio[Int(0.5 * sampleRate)..<Int(0.7 * sampleRate)])
        #expect(first != second, "a real hand never repeats a strum exactly")
    }

    @Test("A tempo-scaled render stretches in time")
    func tempoScaling() {
        let full = TimelineCompiler.compile(fixtureSong())
        let slow = TimelineCompiler.compile(fixtureSong(), options: .init(tempoScale: 0.5))

        let fastAudio = TimelineRenderer.render(full)
        let slowAudio = TimelineRenderer.render(slow)

        #expect(slowAudio.count > fastAudio.count)
        // At half speed the second strum lands at 1.0 s rather than 0.5 s.
        let atOneSecond = SignalAnalysis.rms(
            slowAudio, atTime: 1.0, windowSeconds: 0.05, sampleRate: sampleRate
        )
        #expect(atOneSecond > 0.005)
    }
}
