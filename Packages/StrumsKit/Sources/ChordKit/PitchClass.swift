import Foundation

/// One of the twelve pitch classes, C = 0 through B = 11.
///
/// Octave-agnostic on purpose: chord identity never depends on octave, and
/// keeping them separate stops voicing code from accidentally comparing a
/// chord root against a fretted note's absolute pitch.
public struct PitchClass: Hashable, Sendable, Codable {
    /// Always normalised to 0..<12.
    public let value: Int

    public init(_ value: Int) {
        self.value = ((value % 12) + 12) % 12
    }

    public static let c = PitchClass(0)
    public static let d = PitchClass(2)
    public static let e = PitchClass(4)
    public static let f = PitchClass(5)
    public static let g = PitchClass(7)
    public static let a = PitchClass(9)
    public static let b = PitchClass(11)

    /// Transpose by a signed number of semitones, wrapping within the octave.
    public func transposed(by semitones: Int) -> PitchClass {
        PitchClass(value + semitones)
    }

    private static let sharpNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    private static let flatNames = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

    /// Spelling preference matters for readability, not identity: guitarists
    /// expect Bb in F major and A# essentially never.
    public func name(preferFlats: Bool = false) -> String {
        preferFlats ? Self.flatNames[value] : Self.sharpNames[value]
    }

    /// Parses a note letter with optional accidentals, e.g. "C", "F#", "Bb", "Dbb".
    /// Returns `nil` for anything that isn't a valid note name.
    public init?(name: String) {
        guard let letter = name.first else { return nil }
        let base: Int
        switch letter {
        case "C", "c": base = 0
        case "D", "d": base = 2
        case "E", "e": base = 4
        case "F", "f": base = 5
        case "G", "g": base = 7
        case "A", "a": base = 9
        case "B", "b": base = 11
        default: return nil
        }

        var offset = 0
        for accidental in name.dropFirst() {
            switch accidental {
            case "#", "♯": offset += 1
            case "b", "♭": offset -= 1
            default: return nil
            }
        }
        self.init(base + offset)
    }
}

extension PitchClass: CustomStringConvertible {
    public var description: String { name() }
}
