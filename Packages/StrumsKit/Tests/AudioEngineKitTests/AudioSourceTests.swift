import ChordKit
import Foundation
import SongKit
import Testing
@testable import AudioEngineKit

private let sampleRate = 44_100.0

private func temporaryURL(_ ext: String = "wav") -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("source-test-\(UUID().uuidString).\(ext)")
}

private func sine(frequency: Double, seconds: Double) -> [Float] {
    (0..<Int(seconds * sampleRate)).map { index in
        0.5 * Float(sin(2 * .pi * frequency * Double(index) / sampleRate))
    }
}

@Suite("Audio sources")
struct AudioSourceTests {

    @Test("A synthesised source renders the chart it was given")
    func synthesisedSource() throws {
        let song = Song(
            id: "s",
            title: "S",
            artist: "T",
            tempo: 120,
            sections: [
                Section(
                    name: "S",
                    kind: .verse,
                    bars: [.whole(Chord(symbol: "C")!, beats: 4)],
                    strummingPatternID: "all-down"
                )
            ]
        )
        let timeline = TimelineCompiler.compile(song)
        let samples = try SynthesisedAudioSource(timeline: timeline)
            .loadSamples(sampleRate: sampleRate)

        #expect(!samples.isEmpty)
        #expect(SignalAnalysis.peak(samples) > 0.01)
    }

    @Test("A file source reads back what was written to disk")
    func fileRoundTrip() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let original = sine(frequency: 220, seconds: 0.5)
        try WAVWriter.write(original, sampleRate: sampleRate, to: url)

        let loaded = try FileAudioSource(url: url).loadSamples(sampleRate: sampleRate)

        #expect(loaded.count == original.count, "every frame should survive the round trip")

        // Compared sample by sample rather than by estimated pitch: a pure sine
        // is octave-ambiguous under autocorrelation, and this is a stronger
        // claim anyway. The only permitted loss is 16-bit quantisation, which
        // is a step of about 3e-5.
        var largestError: Float = 0
        for (wrote, read) in zip(original, loaded) {
            largestError = max(largestError, abs(wrote - read))
        }
        #expect(largestError < 1e-3, "worst sample differed by \(largestError)")
    }

    @Test("A file at a different sample rate is converted, not misread")
    func resampling() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }

        // Written at 22.05k, loaded at 44.1k. Reading the samples without
        // converting them would play the file twice as fast and an octave up,
        // which is the failure worth pinning.
        let lowRate = 22_050.0
        let samples = (0..<Int(0.5 * lowRate)).map { index in
            0.5 * Float(sin(2 * .pi * 220 * Double(index) / lowRate))
        }
        try WAVWriter.write(samples, sampleRate: lowRate, to: url)

        let loaded = try FileAudioSource(url: url).loadSamples(sampleRate: sampleRate)

        #expect(
            abs(Double(loaded.count) - Double(samples.count) * 2) < 512,
            "half a second at 44.1k is about 22050 frames, got \(loaded.count)"
        )

        // The converted signal should track a 220 Hz reference generated at the
        // target rate. Compared away from the edges, where the resampler's
        // filter rings.
        let reference = sine(frequency: 220, seconds: 0.5)
        let start = 2_000
        let end = min(loaded.count, reference.count) - 2_000
        var errorEnergy = 0.0
        for index in start..<end {
            let delta = Double(loaded[index] - reference[index])
            errorEnergy += delta * delta
        }
        let rmsError = (errorEnergy / Double(end - start)).squareRoot()
        #expect(rmsError < 0.05, "converted signal diverged from the reference by \(rmsError) RMS")
    }

    @Test("A missing file reports an error rather than returning silence")
    func missingFile() {
        let url = temporaryURL()
        #expect(throws: (any Error).self) {
            try FileAudioSource(url: url).loadSamples(sampleRate: sampleRate)
        }
    }

    @Test("A file that is not audio is refused")
    func notAudio() throws {
        let url = temporaryURL("txt")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("this is not a song".utf8).write(to: url)

        #expect(throws: (any Error).self) {
            try FileAudioSource(url: url).loadSamples(sampleRate: sampleRate)
        }
    }

    @Test("Both sources satisfy the same protocol, so the player can hold either")
    func interchangeable() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        try WAVWriter.write(sine(frequency: 330, seconds: 0.2), sampleRate: sampleRate, to: url)

        let song = Song(
            id: "s",
            title: "S",
            artist: "T",
            tempo: 120,
            sections: [
                Section(
                    name: "S",
                    kind: .verse,
                    bars: [.whole(Chord(symbol: "G")!, beats: 4)],
                    strummingPatternID: "all-down"
                )
            ]
        )

        let sources: [any AudioSource] = [
            SynthesisedAudioSource(timeline: TimelineCompiler.compile(song)),
            FileAudioSource(url: url),
        ]

        for source in sources {
            let samples = try source.loadSamples(sampleRate: sampleRate)
            #expect(!samples.isEmpty)
            #expect(SignalAnalysis.allFinite(samples))
        }
    }
}
