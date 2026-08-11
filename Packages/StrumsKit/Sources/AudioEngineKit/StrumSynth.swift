import ChordKit
import Foundation
import SongKit

/// Turns a fretted shape into the sound of a hand crossing the strings.
///
/// A strum is not a chord played at once. The pick reaches each string in turn,
/// and that stagger — a few milliseconds per string — is most of what separates
/// a strum from a keyboard stab. Direction decides which end it starts from.
public struct StrumSynth: Sendable {

    public struct Settings: Sendable {
        public var sampleRate: Double
        /// Seconds between adjacent strings on a downstroke.
        public var downStagger: Double
        /// Upstrokes are usually faster and lighter than downstrokes.
        public var upStagger: Double
        /// How long a rung string takes to fall silent.
        public var decaySeconds: Double
        /// Decay of a muted chuck — short enough to read as percussion.
        public var muteDecaySeconds: Double
        /// Level of an unaccented strum. Accents scale above this.
        public var amplitude: Float
        public var accentAmplitude: Float
        /// Upstrokes commonly catch only the higher strings.
        public var upstrokeStringCount: Int
        public var tuning: Tuning

        public init(
            sampleRate: Double = 44_100,
            downStagger: Double = 0.014,
            upStagger: Double = 0.010,
            decaySeconds: Double = 2.2,
            muteDecaySeconds: Double = 0.09,
            amplitude: Float = 0.20,
            accentAmplitude: Float = 0.30,
            upstrokeStringCount: Int = 4,
            tuning: Tuning = .standard
        ) {
            self.sampleRate = sampleRate
            self.downStagger = downStagger
            self.upStagger = upStagger
            self.decaySeconds = decaySeconds
            self.muteDecaySeconds = muteDecaySeconds
            self.amplitude = amplitude
            self.accentAmplitude = accentAmplitude
            self.upstrokeStringCount = upstrokeStringCount
            self.tuning = tuning
        }

        public static let `default` = Settings()
    }

    /// One string sounding at an offset from the start of the strum.
    ///
    /// `stringIndex` identifies which physical string this is, so a renderer
    /// can stop whatever that string was already ringing. A guitar has six
    /// strings, not an unbounded pool of voices.
    public struct ScheduledVoice: Sendable {
        public let stringIndex: Int
        public let sampleOffset: Int
        public var voice: KarplusStrongVoice
    }

    /// Builds the voices for one strum across a shape.
    ///
    /// Returns an empty array for a rest, and for a shape with every string
    /// muted — both are silent, and neither is an error.
    public static func voices(
        for voicing: Voicing,
        direction: StrumDirection,
        accent: Bool,
        settings: Settings = .default,
        seed: UInt64 = 0x5EED
    ) -> [ScheduledVoice] {
        guard direction != .rest else { return [] }

        // Sounding strings, paired with their index so stagger follows physical
        // string order rather than position in a compacted list.
        var sounding: [(stringIndex: Int, midi: Int)] = []
        for (stringIndex, fret) in voicing.frets.enumerated() {
            guard let fret, stringIndex < settings.tuning.stringCount else { continue }
            sounding.append((stringIndex, settings.tuning.midiNote(string: stringIndex, fret: fret)))
        }
        guard !sounding.isEmpty else { return [] }

        let isUp = direction == .up
        if isUp {
            // The pick starts at the thin end and often does not reach the bass
            // strings, so keep the highest few.
            sounding = Array(sounding.suffix(settings.upstrokeStringCount))
            sounding.reverse()
        }

        let stagger = isUp ? settings.upStagger : settings.downStagger
        let isMuted = direction == .mute
        let peak = accent ? settings.accentAmplitude : settings.amplitude

        return sounding.enumerated().map { order, string in
            ScheduledVoice(
                stringIndex: string.stringIndex,
                sampleOffset: Int(Double(order) * stagger * settings.sampleRate),
                voice: KarplusStrongVoice(
                    frequency: frequency(forMIDINote: string.midi),
                    sampleRate: settings.sampleRate,
                    decaySeconds: isMuted ? settings.muteDecaySeconds : settings.decaySeconds,
                    // A muted string is damped by the palm, which kills the
                    // highs first — so the chuck is dark as well as short.
                    brightness: isMuted ? 0.25 : 0.5,
                    amplitude: isMuted ? peak * 0.7 : peak,
                    // Vary the excitation per string so the six plucks are not
                    // copies of one another.
                    seed: seed &+ UInt64(string.stringIndex &* 7919)
                )
            )
        }
    }
}

/// A metronome click: a short decaying sine.
///
/// Deliberately not a Karplus-Strong voice — a click wants a fixed, dry
/// envelope, not a ringing string.
public struct ClickVoice: Sendable {
    private var phase: Double
    private let phaseIncrement: Double
    private var remaining: Int
    private let totalSamples: Double
    private let amplitude: Float

    public init(
        frequency: Double,
        sampleRate: Double,
        durationSeconds: Double = 0.04,
        amplitude: Float = 0.25
    ) {
        self.phase = 0
        self.phaseIncrement = 2 * .pi * frequency / sampleRate
        self.totalSamples = durationSeconds * sampleRate
        self.remaining = Int(totalSamples)
        self.amplitude = amplitude
    }

    public var isRinging: Bool { remaining > 0 }

    public mutating func nextSample() -> Float {
        guard remaining > 0 else { return 0 }
        let progress = 1.0 - Double(remaining) / totalSamples
        let envelope = Float(exp(-6.0 * progress))
        let value = Float(sin(phase)) * envelope * amplitude
        phase += phaseIncrement
        remaining -= 1
        return value
    }

    public mutating func render(into destination: inout [Float], offset: Int) {
        var index = offset
        while index < destination.count, remaining > 0 {
            destination[index] += nextSample()
            index += 1
        }
    }
}
