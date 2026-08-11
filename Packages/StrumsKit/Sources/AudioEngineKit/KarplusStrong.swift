import Foundation

/// Converts a MIDI note number to its frequency in hertz. A4 = 69 = 440 Hz.
public func frequency(forMIDINote note: Int) -> Double {
    440.0 * pow(2.0, (Double(note) - 69.0) / 12.0)
}

/// A single plucked string, synthesised rather than sampled.
///
/// Karplus-Strong: fill a delay line with noise, then circulate it through a
/// lowpass with slight loss. The delay length sets the pitch, the loss sets the
/// decay, and the lowpass is why the tone darkens as it rings out — which is
/// what makes it read as a plucked string instead of a filtered noise burst.
///
/// Chosen over sampling because it needs no audio assets at all, retunes to any
/// pitch exactly, and can be asserted on numerically in tests.
public struct KarplusStrongVoice: Sendable {
    private var buffer: [Float]
    private var writeIndex: Int
    /// Loop delay in samples, fractional. Sets the pitch.
    private let delay: Double
    /// Per-loop gain, just under 1. Sets how long the string rings.
    private let feedback: Float
    /// Lowpass mix. Higher is brighter and rings longer at high frequencies.
    private let brightness: Float
    private var lastSample: Float
    private var remainingSamples: Int
    private let amplitude: Float

    /// - Parameters:
    ///   - frequency: pitch in hertz.
    ///   - sampleRate: render rate.
    ///   - decaySeconds: roughly how long the note takes to fall silent.
    ///   - brightness: 0.5 is a neutral pluck; higher is brighter.
    ///   - amplitude: peak level of the initial excitation.
    ///   - seed: fixes the noise burst, so renders are reproducible and tests
    ///     are not flaky.
    public init(
        frequency: Double,
        sampleRate: Double,
        decaySeconds: Double = 2.5,
        brightness: Float = 0.5,
        amplitude: Float = 0.5,
        seed: UInt64 = 0x5EED
    ) {
        precondition(frequency > 0, "frequency must be positive")
        precondition(sampleRate > 0, "sample rate must be positive")

        // The two-point averaging filter contributes half a sample of delay, so
        // the delay line is shortened to compensate. Without this the string
        // renders consistently flat, worsening as pitch rises.
        let loopDelay = max(2.0, sampleRate / frequency - 0.5)
        self.delay = loopDelay

        let capacity = Int(loopDelay.rounded(.up)) + 2
        var generator = SplitMix64(seed: seed)
        self.buffer = (0..<capacity).map { index in
            // Only the delay-line portion carries the excitation; the couple of
            // spare samples exist for interpolation to read past the end.
            index < Int(loopDelay) ? Float(generator.nextUnit()) * amplitude : 0
        }
        self.writeIndex = 0
        self.brightness = brightness
        self.amplitude = amplitude
        self.lastSample = 0

        // Convert a decay time into per-loop gain: after `decaySeconds` the
        // amplitude should have fallen by 60 dB.
        let loopsPerSecond = sampleRate / loopDelay
        let totalLoops = max(1.0, decaySeconds * loopsPerSecond)
        self.feedback = Float(pow(10.0, -3.0 / totalLoops))

        self.remainingSamples = Int(decaySeconds * sampleRate)
    }

    /// True while the string still has energy worth rendering.
    public var isRinging: Bool { remainingSamples > 0 }

    /// Produces the next sample and advances the string's state.
    public mutating func nextSample() -> Float {
        guard remainingSamples > 0 else { return 0 }
        remainingSamples -= 1

        let capacity = buffer.count
        // Read `delay` samples behind the write head, interpolating between
        // neighbours so that non-integer delays still land on the exact pitch.
        let readPosition = Double(writeIndex) - delay
        let wrapped = readPosition < 0 ? readPosition + Double(capacity) : readPosition
        let lowIndex = Int(wrapped)
        let fraction = Float(wrapped - Double(lowIndex))
        let a = buffer[lowIndex % capacity]
        let b = buffer[(lowIndex + 1) % capacity]
        let output = a + (b - a) * fraction

        // Lowpass in the feedback path, then loss.
        let filtered = brightness * output + (1 - brightness) * lastSample
        lastSample = output
        buffer[writeIndex] = filtered * feedback

        writeIndex = (writeIndex + 1) % capacity
        return output
    }

    /// Renders `count` samples, adding into `destination` at `offset`.
    ///
    /// Additive so that overlapping strings mix without an intermediate buffer.
    ///
    /// `fadeOutOverLast` ramps the final samples of the span to silence. It is
    /// how a string is stopped when the pick strikes it again: cutting a
    /// ringing string dead would leave a step in the waveform and click.
    public mutating func render(
        into destination: inout [Float],
        offset: Int,
        count: Int,
        fadeOutOverLast fadeSamples: Int = 0
    ) {
        guard offset < destination.count else { return }
        let end = min(offset + count, destination.count)
        guard end > offset else { return }

        let span = end - offset
        let fade = min(max(0, fadeSamples), span)
        let fadeStart = span - fade

        var index = offset
        var position = 0
        while index < end, remainingSamples > 0 {
            var sample = nextSample()
            if fade > 0, position >= fadeStart {
                let progress = Float(position - fadeStart) / Float(fade)
                sample *= 1 - progress
            }
            destination[index] += sample
            index += 1
            position += 1
        }
    }
}

/// Small deterministic PRNG, so a rendered strum is byte-identical every run.
///
/// `SystemRandomNumberGenerator` would make waveform assertions flaky, and
/// reproducibility is worth more here than cryptographic quality.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform in -1..<1, the excitation range for a pluck.
    ///
    /// The shift takes the top 53 bits, so the divisor must be 2^53 — dividing
    /// by 2^52 would widen the range to -1..<3 and let plucks exceed full scale.
    mutating func nextUnit() -> Double {
        Double(next() >> 11) / Double(1 << 53) * 2.0 - 1.0
    }
}
