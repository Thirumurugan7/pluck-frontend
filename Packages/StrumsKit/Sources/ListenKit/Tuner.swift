import Foundation

/// The six strings of a guitar in standard tuning.
public enum GuitarString: Int, CaseIterable, Sendable, Hashable {
    case lowE, a, d, g, b, highE

    /// MIDI note of the open string.
    public var midiNote: Int {
        switch self {
        case .lowE: 40
        case .a: 45
        case .d: 50
        case .g: 55
        case .b: 59
        case .highE: 64
        }
    }

    public var frequency: Double {
        440.0 * pow(2.0, (Double(midiNote) - 69.0) / 12.0)
    }

    /// What the tuner prints. Both E strings are called E, which is what a
    /// player expects; they are told apart by position, not by name.
    public var name: String {
        switch self {
        case .lowE, .highE: "E"
        case .a: "A"
        case .d: "D"
        case .g: "G"
        case .b: "B"
        }
    }
}

/// What the tuner display shows for a detected pitch.
public struct TunerReading: Sendable, Hashable {
    public let frequency: Double
    /// Nearest chromatic note.
    public let midiNote: Int
    public let noteName: String
    /// Distance from the nearest chromatic note, negative flat, positive sharp.
    public let cents: Double
    /// Nearest open string, when the pitch is close enough to be one.
    public let nearestString: GuitarString?
    /// Distance from that string's pitch. Different from `cents` whenever the
    /// string is more than half a semitone out — a B string tuned a whole tone
    /// sharp reads 0 cents from C chromatically but +200 from where it belongs,
    /// and it is the second number the player needs.
    public let centsFromString: Double?
    public let confidence: Double

    /// Within this, the note reads as in tune. Five cents is about the limit
    /// of what a good ear hears on a single sustained note.
    public static let inTuneCents = 5.0

    public var isInTune: Bool { abs(cents) <= Self.inTuneCents }
    public var isFlat: Bool { cents < -Self.inTuneCents }
    public var isSharp: Bool { cents > Self.inTuneCents }
}

/// Turns a frequency into something a player can act on.
public struct Tuner: Sendable {

    /// How far from an open string a pitch may sit and still be attributed to
    /// it. Three semitones covers a badly slack string without letting the
    /// display jump to a neighbour mid-turn.
    public var stringCaptureCents: Double

    public init(stringCaptureCents: Double = 300) {
        self.stringCaptureCents = stringCaptureCents
    }

    private static let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    public func reading(for frequency: Double, confidence: Double = 1.0) -> TunerReading? {
        guard frequency > 0 else { return nil }

        // Continuous MIDI position, then the nearest whole note and the
        // remainder in cents.
        let exact = 69.0 + 12.0 * log2(frequency / 440.0)
        let nearest = Int(exact.rounded())
        let cents = (exact - Double(nearest)) * 100.0

        let string = GuitarString.allCases.min { first, second in
            abs(centsBetween(frequency, first.frequency))
                < abs(centsBetween(frequency, second.frequency))
        }
        let capturedString = string.flatMap { candidate in
            abs(centsBetween(frequency, candidate.frequency)) <= stringCaptureCents
                ? candidate
                : nil
        }

        return TunerReading(
            frequency: frequency,
            midiNote: nearest,
            noteName: Self.noteNames[((nearest % 12) + 12) % 12],
            cents: cents,
            nearestString: capturedString,
            centsFromString: capturedString.map { centsBetween(frequency, $0.frequency) },
            confidence: confidence
        )
    }

    public func reading(for result: PitchDetector.Result) -> TunerReading? {
        reading(for: result.frequency, confidence: result.confidence)
    }

    private func centsBetween(_ measured: Double, _ reference: Double) -> Double {
        1_200 * log2(measured / reference)
    }
}

/// Smooths a stream of readings so the needle does not twitch.
///
/// A raw detector output jumps by several cents frame to frame even on a
/// perfectly steady note. Players read that as the tuner being broken, so the
/// display is fed a median rather than the latest value — median specifically,
/// because it rejects the occasional octave outlier that a mean would smear
/// across the whole reading.
public struct ReadingSmoother: Sendable {
    private var window: [Double] = []
    private let capacity: Int

    public init(capacity: Int = 7) {
        self.capacity = max(1, capacity)
    }

    public mutating func add(_ frequency: Double) -> Double {
        window.append(frequency)
        if window.count > capacity {
            window.removeFirst()
        }
        let sorted = window.sorted()
        return sorted[sorted.count / 2]
    }

    public mutating func reset() {
        window.removeAll()
    }

    public var isWarm: Bool { window.count >= capacity }
}
