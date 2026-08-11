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

    /// When the metronome sounds.
    public enum ClickMode: Sendable {
        case off
        /// Only during the count-in, then out of the way. The usual choice:
        /// a click running under the whole song fights the guitar.
        case countIn
        case everyBeat
    }

    public struct Options: Sendable {
        public var synth: StrumSynth.Settings
        public var clickMode: ClickMode
        /// Extra time rendered past the last event so final strums ring out
        /// rather than being cut off at the buffer edge.
        public var tailSeconds: Double
        /// Scales the mix down if it would otherwise clip.
        public var normalize: Bool
        /// Ramp applied when a string is restruck, in seconds. Long enough to
        /// avoid a click, short enough not to smear the attack.
        public var restrikeFadeSeconds: Double

        public init(
            synth: StrumSynth.Settings = .default,
            clickMode: ClickMode = .off,
            tailSeconds: Double = 2.5,
            normalize: Bool = true,
            restrikeFadeSeconds: Double = 0.008
        ) {
            self.synth = synth
            self.clickMode = clickMode
            self.tailSeconds = tailSeconds
            self.normalize = normalize
            self.restrikeFadeSeconds = restrikeFadeSeconds
        }

        public static let `default` = Options()
    }

    /// A single pluck, resolved to an absolute position in the output buffer.
    private struct Pluck {
        let stringIndex: Int
        let startSample: Int
        var voice: KarplusStrongVoice
    }

    /// Renders the timeline to a mono buffer at the synth's sample rate.
    public static func render(_ timeline: Timeline, options: Options = .default) -> [Float] {
        let sampleRate = options.synth.sampleRate
        let totalSamples = Int((timeline.duration + options.tailSeconds) * sampleRate)
        guard totalSamples > 0 else { return [] }

        var output = [Float](repeating: 0, count: totalSamples)
        var plucks: [Pluck] = []
        var clicks: [(sample: Int, isDownbeat: Bool)] = []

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
                for scheduled in StrumSynth.voices(
                    for: voicing,
                    direction: direction,
                    accent: accent,
                    settings: options.synth,
                    seed: 0x5EED &+ strumCounter &* 104_729
                ) {
                    plucks.append(
                        Pluck(
                            stringIndex: scheduled.stringIndex,
                            startSample: startSample + scheduled.sampleOffset,
                            voice: scheduled.voice
                        )
                    )
                }

            case let .beat(index, isDownbeat):
                // Count-in beats are numbered below zero by the compiler.
                let isCountIn = index < 0
                let wanted = switch options.clickMode {
                case .off: false
                case .countIn: isCountIn
                case .everyBeat: true
                }
                if wanted {
                    clicks.append((startSample, isDownbeat))
                }

            case .sectionStart, .lyric:
                continue
            }
        }

        renderPlucks(plucks, into: &output, options: options, sampleRate: sampleRate)

        for click in clicks {
            var voice = ClickVoice(
                frequency: click.isDownbeat ? 1_600 : 1_000,
                sampleRate: sampleRate,
                amplitude: click.isDownbeat ? 0.22 : 0.13
            )
            voice.render(into: &output, offset: click.sample)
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

    /// Mixes plucks with one voice per physical string.
    ///
    /// A guitar has six strings. Striking one stops whatever it was ringing,
    /// so each string's notes are rendered in sequence and cut short — with a
    /// short ramp, to avoid a step in the waveform — when the pick returns to
    /// it. Without this the mix accumulates every note ever played: at a
    /// typical tempo that is dozens of strings ringing at once, which reads as
    /// mud and drags the whole file quiet once it is normalised.
    private static func renderPlucks(
        _ plucks: [Pluck],
        into output: inout [Float],
        options: Options,
        sampleRate: Double
    ) {
        let fadeSamples = Int(options.restrikeFadeSeconds * sampleRate)
        let totalSamples = output.count

        let byString = Dictionary(grouping: plucks, by: \.stringIndex)
        // Iterate strings in a fixed order. Floating-point addition is not
        // associative, so leaving this to the dictionary's own ordering would
        // make an otherwise identical render differ in its last bits.
        for stringIndex in byString.keys.sorted() {
            guard let stringPlucks = byString[stringIndex] else { continue }
            let ordered = stringPlucks.sorted { $0.startSample < $1.startSample }
            for (index, pluck) in ordered.enumerated() {
                guard pluck.startSample < totalSamples else { continue }

                // Ring until this string is struck again, or to the end of the
                // buffer if it never is.
                let limit = index + 1 < ordered.count
                    ? ordered[index + 1].startSample
                    : totalSamples
                let count = min(limit, totalSamples) - pluck.startSample
                guard count > 0 else { continue }

                var voice = pluck.voice
                voice.render(
                    into: &output,
                    offset: pluck.startSample,
                    count: count,
                    fadeOutOverLast: index + 1 < ordered.count ? fadeSamples : 0
                )
            }
        }
    }
}
