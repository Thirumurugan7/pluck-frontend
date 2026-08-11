import ChordKit
import Foundation
import SongKit

/// Renders a compiled `Timeline` to raw samples, offline.
///
/// Realtime playback and this renderer read the same timeline and follow the
/// same rules, so what you hear on device is what an offline bounce produces.
/// It also makes the whole audio path testable without any device, output
/// route, or wall clock involved — a strum's presence and pitch become
/// assertions over an array of floats.
public struct TimelineRenderer: Sendable {

    public struct Options: Sendable {
        public var synth: StrumSynth.Settings
        /// Adds a metronome click on every beat.
        public var includeClick: Bool
        /// Extra time rendered past the last event so final strums ring out
        /// rather than being cut off at the buffer edge.
        public var tailSeconds: Double
        /// Scales the mix down if it would otherwise clip.
        public var normalize: Bool

        public init(
            synth: StrumSynth.Settings = .default,
            includeClick: Bool = false,
            tailSeconds: Double = 2.5,
            normalize: Bool = true
        ) {
            self.synth = synth
            self.includeClick = includeClick
            self.tailSeconds = tailSeconds
            self.normalize = normalize
        }

        public static let `default` = Options()
    }

    /// Renders the timeline to a mono buffer at the synth's sample rate.
    public static func render(_ timeline: Timeline, options: Options = .default) -> [Float] {
        let sampleRate = options.synth.sampleRate
        let totalSamples = Int((timeline.duration + options.tailSeconds) * sampleRate)
        guard totalSamples > 0 else { return [] }

        var output = [Float](repeating: 0, count: totalSamples)
        var currentVoicing: Voicing?
        // Advances per strum so successive strums on the same chord differ
        // slightly, the way a real hand never repeats itself exactly.
        var strumCounter: UInt64 = 0

        for timed in timeline.events {
            let startSample = Int(timed.time * sampleRate)
            guard startSample < totalSamples else { continue }

            switch timed.event {
            case let .chordChange(_, shape):
                currentVoicing = ChordLibrary.preferredVoicing(
                    for: shape,
                    tuning: options.synth.tuning
                )

            case let .strum(direction, accent):
                // Ordering in the compiler guarantees a chord is known before
                // any strum that plays it; a nil here means a chart with strums
                // before its first chord, which sounds like nothing.
                guard let voicing = currentVoicing else { continue }
                strumCounter &+= 1
                let voices = StrumSynth.voices(
                    for: voicing,
                    direction: direction,
                    accent: accent,
                    settings: options.synth,
                    seed: 0x5EED &+ strumCounter &* 104_729
                )
                for scheduled in voices {
                    var voice = scheduled.voice
                    let offset = startSample + scheduled.sampleOffset
                    guard offset < totalSamples else { continue }
                    voice.render(into: &output, offset: offset, count: totalSamples - offset)
                }

            case let .beat(_, isDownbeat):
                guard options.includeClick else { continue }
                var click = ClickVoice(
                    frequency: isDownbeat ? 1_600 : 1_000,
                    sampleRate: sampleRate,
                    amplitude: isDownbeat ? 0.3 : 0.18
                )
                click.render(into: &output, offset: startSample)

            case .sectionStart, .lyric:
                continue
            }
        }

        if options.normalize {
            let peak = output.reduce(Float(0)) { max($0, abs($1)) }
            if peak > 1.0 {
                let scale = 1.0 / peak
                for index in output.indices {
                    output[index] *= scale
                }
            }
        }

        return output
    }
}
