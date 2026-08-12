import Foundation
import AudioEngineKit
import ChordKit
import SongKit
import Testing
@testable import ListenKit

private let sampleRate = 44_100.0

/// Sharp decaying impulses at given times — an idealised strum train.
private func clickTrain(at times: [TimeInterval], duration: Double) -> [Float] {
    var buffer = [Float](repeating: 0, count: Int(duration * sampleRate))
    for time in times {
        let start = Int(time * sampleRate)
        let length = Int(0.05 * sampleRate)
        for offset in 0..<length where start + offset < buffer.count {
            let progress = Double(offset) / Double(length)
            let envelope = exp(-14 * progress)
            let tone = sin(2 * .pi * 300 * Double(offset) / sampleRate)
            buffer[start + offset] += Float(envelope * tone * 0.7)
        }
    }
    return buffer
}

private func chord(_ symbol: String) -> Chord {
    guard let chord = Chord(symbol: symbol) else { fatalError("bad fixture chord") }
    return chord
}

@Suite("Onset detection")
struct OnsetDetectorTests {
    private var detector: OnsetDetector { OnsetDetector(sampleRate: sampleRate) }

    @Test("Evenly spaced strikes are all found, at roughly the right times")
    func evenTrain() {
        let expected: [TimeInterval] = [0.2, 0.7, 1.2, 1.7, 2.2]
        let onsets = detector.detect(clickTrain(at: expected, duration: 2.8))

        #expect(onsets.count == expected.count, "found \(onsets.count) of \(expected.count)")
        for (found, wanted) in zip(onsets, expected) {
            #expect(abs(found - wanted) < 0.02, "onset at \(found)s, expected \(wanted)s")
        }
    }

    @Test("Silence yields no onsets")
    func silence() {
        #expect(detector.detect([Float](repeating: 0, count: 44_100)).isEmpty)
    }

    @Test("One strum is reported once, not once per string")
    func strumIsOneOnset() {
        // Six strings spread over ~15 ms. Without a refractory period this
        // would come back as six separate strikes.
        let voicing = Voicing([-1, 3, 2, 0, 1, 0])
        var buffer = [Float](repeating: 0, count: Int(1.5 * sampleRate))
        for scheduled in StrumSynth.voices(for: voicing, direction: .down, accent: true) {
            var voice = scheduled.voice
            let offset = Int(0.3 * sampleRate) + scheduled.sampleOffset
            voice.render(into: &buffer, offset: offset, count: buffer.count - offset)
        }

        let onsets = detector.detect(buffer)
        #expect(onsets.count == 1, "a single strum produced \(onsets.count) onsets")
        if let first = onsets.first {
            #expect(abs(first - 0.3) < 0.03)
        }
    }

    @Test("Strums on top of a ringing chord are still found")
    func onsetsOverSustain() {
        // The hard case: the guitar is already sounding, so total energy barely
        // changes. Pre-emphasis is what makes the new attack visible.
        let song = Song(
            id: "sustain",
            title: "Sustain",
            artist: "Test",
            tempo: 100,
            sections: [
                Section(
                    name: "S",
                    kind: .verse,
                    bars: Array(repeating: Bar.whole(chord("G"), beats: 4), count: 2),
                    strummingPatternID: "all-down"
                )
            ]
        )
        let timeline = TimelineCompiler.compile(song)
        let audio = TimelineRenderer.render(timeline, options: .init(normalize: false))

        let expected = StrumScorer.expectedTimes(in: timeline)
        let onsets = detector.detect(audio)

        #expect(
            onsets.count >= expected.count - 1,
            "found \(onsets.count) onsets for \(expected.count) strums"
        )
    }

    @Test("The detection function is available for display")
    func detectionCurve() {
        let flux = detector.detectionFunction(clickTrain(at: [0.2, 0.6], duration: 1.0))
        #expect(!flux.isEmpty)
        #expect(flux.allSatisfy { $0 >= 0 }, "flux is half-wave rectified")
        #expect(flux.contains { $0 > 0 })
    }
}

@Suite("Strum scoring")
struct StrumScorerTests {
    private var scorer: StrumScorer { StrumScorer() }

    @Test("Playing exactly on the beat scores perfect throughout")
    func perfectRun() {
        let expected: [TimeInterval] = [0, 0.5, 1.0, 1.5]
        let score = scorer.score(expected: expected, detected: expected)

        #expect(score.accuracy == 1.0)
        #expect(score.perfectCount == 4)
        #expect(score.strums.allSatisfy { $0.verdict == .perfect })
    }

    @Test("Consistent lateness is reported as lateness, not as inaccuracy")
    func consistentlyLate() {
        let expected: [TimeInterval] = [0, 0.5, 1.0, 1.5]
        let played = expected.map { $0 + 0.07 }
        let score = scorer.score(expected: expected, detected: played)

        #expect(score.accuracy == 1.0, "every strum landed inside the hit window")
        #expect(score.strums.allSatisfy { $0.verdict == .late })
        let mean = try! #require(score.meanOffset)
        #expect(abs(mean - 0.07) < 0.001)
        // Dragging steadily is a different fault from being scattered, and the
        // deviation is what tells them apart.
        #expect((score.offsetDeviation ?? 1) < 0.005)
    }

    @Test("Scattered timing shows up as spread even when the average looks fine")
    func scattered() {
        let expected: [TimeInterval] = [0, 0.5, 1.0, 1.5]
        let played: [TimeInterval] = [-0.08, 0.58, 0.92, 1.58]
        let score = scorer.score(expected: expected, detected: played)

        #expect(abs(score.meanOffset ?? 0) < 0.02, "the average cancels out")
        #expect((score.offsetDeviation ?? 0) > 0.05, "but the spread is large")
    }

    @Test("Early and late are distinguished")
    func direction() {
        let score = scorer.score(expected: [1.0, 2.0], detected: [0.92, 2.08])
        #expect(score.strums[0].verdict == .early)
        #expect(score.strums[1].verdict == .late)
    }

    @Test("A strum nowhere near the beat is a miss, not a very late hit")
    func missed() {
        let score = scorer.score(expected: [1.0], detected: [1.5])
        #expect(score.strums[0].verdict == .missed)
        #expect(score.strums[0].detectedTime == nil)
        #expect(score.accuracy == 0)
    }

    @Test("Playing nothing misses everything")
    func silentPlayer() {
        let score = scorer.score(expected: [0, 0.5, 1.0], detected: [])
        #expect(score.accuracy == 0)
        #expect(score.strums.allSatisfy { $0.verdict == .missed })
        #expect(score.meanOffset == nil)
    }

    @Test("One strike cannot satisfy two beats")
    func noDoubleCounting() {
        // A single sloppy strum between two adjacent beats should answer one of
        // them and leave the other missed, otherwise accuracy inflates.
        let score = scorer.score(expected: [1.0, 1.1], detected: [1.05])
        #expect(score.hitCount == 1)
        #expect(score.strums.filter { $0.verdict == .missed }.count == 1)
    }

    @Test("Strums played where none were written are counted separately")
    func extraStrums() {
        let score = scorer.score(expected: [0, 1.0], detected: [0, 0.5, 1.0])
        #expect(score.accuracy == 1.0)
        #expect(score.extraCount == 1)
    }

    @Test("Expected times are taken straight from the compiled chart")
    func expectedFromTimeline() {
        let song = Song(
            id: "s",
            title: "S",
            artist: "T",
            tempo: 120,
            sections: [
                Section(
                    name: "S",
                    kind: .verse,
                    bars: [.whole(chord("C"), beats: 4)],
                    strummingPatternID: "all-down"
                )
            ]
        )
        let timeline = TimelineCompiler.compile(song)
        #expect(StrumScorer.expectedTimes(in: timeline) == [0.0, 0.5, 1.0, 1.5])
    }

    @Test("Detection and scoring meet: a rendered chart scores against itself")
    func endToEnd() {
        // The whole listening path, exercised on synthesised audio: compile a
        // chart, render it, detect the onsets, score them back against the
        // chart that produced them.
        let song = Song(
            id: "loop",
            title: "Loop",
            artist: "Test",
            tempo: 90,
            sections: [
                Section(
                    name: "S",
                    kind: .verse,
                    bars: Array(repeating: Bar.whole(chord("Am"), beats: 4), count: 3),
                    strummingPatternID: "all-down"
                )
            ]
        )
        let timeline = TimelineCompiler.compile(song)
        let audio = TimelineRenderer.render(timeline, options: .init(normalize: false))
        let onsets = OnsetDetector(sampleRate: sampleRate).detect(audio)
        let score = StrumScorer(perfectWindow: 0.05, hitWindow: 0.15)
            .score(timeline: timeline, detected: onsets)

        #expect(score.accuracy > 0.85, "scored \(score.accuracy) against its own audio")
    }
}
