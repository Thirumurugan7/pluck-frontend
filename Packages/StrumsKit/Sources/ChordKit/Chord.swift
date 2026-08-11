import Foundation

/// The chord qualities that actually turn up in guitar songs.
///
/// Deliberately not exhaustive music theory — every case here is one a chord
/// recogniser can distinguish and a player can be asked to fret.
public enum ChordQuality: String, Hashable, Sendable, Codable, CaseIterable {
    case major, minor
    case dominant7, major7, minor7, minor7flat5
    case diminished, diminished7, augmented
    case sus2, sus4, dominant7sus4
    case add9, sixth, minor6, ninth

    /// Semitone offsets from the root, root included.
    public var intervals: [Int] {
        switch self {
        case .major: [0, 4, 7]
        case .minor: [0, 3, 7]
        case .dominant7: [0, 4, 7, 10]
        case .major7: [0, 4, 7, 11]
        case .minor7: [0, 3, 7, 10]
        case .minor7flat5: [0, 3, 6, 10]
        case .diminished: [0, 3, 6]
        case .diminished7: [0, 3, 6, 9]
        case .augmented: [0, 4, 8]
        case .sus2: [0, 2, 7]
        case .sus4: [0, 5, 7]
        case .dominant7sus4: [0, 5, 7, 10]
        case .add9: [0, 4, 7, 14]
        case .sixth: [0, 4, 7, 9]
        case .minor6: [0, 3, 7, 9]
        case .ninth: [0, 4, 7, 10, 14]
        }
    }

    /// The suffix shown to the user, appended to the root name.
    public var symbol: String {
        switch self {
        case .major: ""
        case .minor: "m"
        case .dominant7: "7"
        case .major7: "maj7"
        case .minor7: "m7"
        case .minor7flat5: "m7b5"
        case .diminished: "dim"
        case .diminished7: "dim7"
        case .augmented: "aug"
        case .sus2: "sus2"
        case .sus4: "sus4"
        case .dominant7sus4: "7sus4"
        case .add9: "add9"
        case .sixth: "6"
        case .minor6: "m6"
        case .ninth: "9"
        }
    }

    /// Every accepted spelling, longest first so that greedy parsing doesn't
    /// read "maj7" as "maj" or "m7b5" as "m7".
    static let parseTable: [(token: String, quality: ChordQuality)] = {
        let raw: [(String, ChordQuality)] = [
            ("maj7", .major7), ("M7", .major7), ("Δ7", .major7), ("Δ", .major7),
            ("m7b5", .minor7flat5), ("min7b5", .minor7flat5), ("ø7", .minor7flat5), ("ø", .minor7flat5),
            ("dim7", .diminished7), ("°7", .diminished7),
            ("dim", .diminished), ("°", .diminished),
            ("7sus4", .dominant7sus4), ("7sus", .dominant7sus4),
            ("sus4", .sus4), ("sus2", .sus2), ("sus", .sus4),
            ("add9", .add9),
            ("aug", .augmented), ("+", .augmented),
            ("min7", .minor7), ("m7", .minor7),
            ("min6", .minor6), ("m6", .minor6),
            ("min", .minor), ("m", .minor), ("-", .minor),
            ("maj", .major), ("M", .major),
            ("9", .ninth), ("7", .dominant7), ("6", .sixth),
        ]
        return raw.sorted { $0.0.count > $1.0.count }
    }()
}

/// A named chord: root, quality, and an optional slash bass note.
///
/// Slash chords matter more on guitar than the theory suggests — D/F# and
/// C/G are ordinary open-position shapes, not jazz exotica.
public struct Chord: Hashable, Sendable, Codable {
    public let root: PitchClass
    public let quality: ChordQuality
    /// Set only when the chord is voiced over a bass note other than the root.
    public let bass: PitchClass?

    public init(root: PitchClass, quality: ChordQuality = .major, bass: PitchClass? = nil) {
        self.root = root
        self.quality = quality
        self.bass = bass == root ? nil : bass
    }

    /// The pitch classes the chord contains, root first, bass excluded if it
    /// already belongs to the chord.
    public var pitchClasses: [PitchClass] {
        var classes = quality.intervals.map { root.transposed(by: $0) }
        if let bass, !classes.contains(bass) {
            classes.insert(bass, at: 0)
        }
        return classes
    }

    public func transposed(by semitones: Int) -> Chord {
        Chord(
            root: root.transposed(by: semitones),
            quality: quality,
            bass: bass?.transposed(by: semitones)
        )
    }

    public func name(preferFlats: Bool = false) -> String {
        let base = root.name(preferFlats: preferFlats) + quality.symbol
        guard let bass else { return base }
        return base + "/" + bass.name(preferFlats: preferFlats)
    }

    /// Parses chart notation: "C", "Am", "F#m7", "Bbmaj7", "D/F#".
    public init?(symbol: String) {
        let trimmed = symbol.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        // Split the slash bass off first so it can't confuse quality parsing.
        let parts = trimmed.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        let bodyText = String(parts[0])
        var bassNote: PitchClass?
        if parts.count == 2 {
            guard let parsed = PitchClass(name: String(parts[1])) else { return nil }
            bassNote = parsed
        }

        // Root is a letter plus any accidentals immediately following it.
        var body = Substring(bodyText)
        guard let letter = body.first, letter.isLetter else { return nil }
        var rootText = String(body.removeFirst())
        while let next = body.first, next == "#" || next == "b" || next == "♯" || next == "♭" {
            // A trailing "b" is only an accidental if something follows it or the
            // chord is bare — "Bb" is B-flat, but "Cb" as a whole chord is too.
            rootText.append(body.removeFirst())
        }
        guard let parsedRoot = PitchClass(name: rootText) else { return nil }

        let remainder = String(body)
        if remainder.isEmpty {
            self.init(root: parsedRoot, quality: .major, bass: bassNote)
            return
        }
        guard let match = ChordQuality.parseTable.first(where: { remainder == $0.token }) else {
            return nil
        }
        self.init(root: parsedRoot, quality: match.quality, bass: bassNote)
    }
}

extension Chord: CustomStringConvertible {
    public var description: String { name() }
}
