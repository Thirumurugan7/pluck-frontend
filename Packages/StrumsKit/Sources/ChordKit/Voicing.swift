import Foundation

/// Open-string pitches, low to high. Standard tuning is EADGBE.
public struct Tuning: Hashable, Sendable, Codable {
    /// MIDI note numbers for each open string, index 0 = lowest.
    public let openStrings: [Int]

    public init(openStrings: [Int]) {
        self.openStrings = openStrings
    }

    /// E2 A2 D3 G3 B3 E4.
    public static let standard = Tuning(openStrings: [40, 45, 50, 55, 59, 64])
    /// Drop D: the low string down a tone.
    public static let dropD = Tuning(openStrings: [38, 45, 50, 55, 59, 64])

    public var stringCount: Int { openStrings.count }

    /// MIDI note produced by fretting `string` at `fret`.
    public func midiNote(string: Int, fret: Int) -> Int {
        openStrings[string] + fret
    }
}

/// A specific way to fret a chord: one entry per string, low to high.
///
/// `nil` means the string is not played. `0` means played open. This
/// distinction is load-bearing for both the diagram (× vs ○) and the
/// synthesiser (a muted string produces no pluck at all).
public struct Voicing: Hashable, Sendable, Codable {
    public let frets: [Int?]
    /// Finger numbers 1–4 per string, `nil` where open, muted, or unspecified.
    public let fingers: [Int?]
    /// Fret a barre spans, if any — drawn as a bar across the diagram.
    public let barre: Barre?

    public struct Barre: Hashable, Sendable, Codable {
        public let fret: Int
        public let fromString: Int
        public let toString: Int

        public init(fret: Int, fromString: Int, toString: Int) {
            self.fret = fret
            self.fromString = fromString
            self.toString = toString
        }
    }

    public init(frets: [Int?], fingers: [Int?]? = nil, barre: Barre? = nil) {
        self.frets = frets
        self.fingers = fingers ?? Array(repeating: nil, count: frets.count)
        self.barre = barre
    }

    /// Convenience for the common tabular form, where -1 means muted.
    public init(_ frets: [Int], barre: Barre? = nil) {
        self.init(frets: frets.map { $0 < 0 ? nil : $0 }, barre: barre)
    }

    public var isPlayable: Bool { frets.contains { $0 != nil } }

    /// Lowest fretted (non-open) fret, or nil if the shape is entirely open.
    public var lowestFrettedFret: Int? {
        frets.compactMap { $0 }.filter { $0 > 0 }.min()
    }

    public var highestFret: Int {
        frets.compactMap { $0 }.max() ?? 0
    }

    /// How far up the neck the shape sits. Diagrams show frets 1–5 when this
    /// is 1, otherwise they shift the window and label the first fret shown.
    public var baseFret: Int {
        guard let lowest = lowestFrettedFret, highestFret > 5 else { return 1 }
        return lowest
    }

    /// Sounding notes as MIDI numbers, low string to high, muted strings dropped.
    public func midiNotes(tuning: Tuning = .standard) -> [Int] {
        frets.enumerated().compactMap { index, fret in
            guard let fret, index < tuning.stringCount else { return nil }
            return tuning.midiNote(string: index, fret: fret)
        }
    }

    /// The distinct pitch classes the shape sounds.
    public func pitchClasses(tuning: Tuning = .standard) -> Set<PitchClass> {
        Set(midiNotes(tuning: tuning).map { PitchClass($0) })
    }

    /// Lowest sounding note's pitch class — what the listener hears as the bass.
    public func bassPitchClass(tuning: Tuning = .standard) -> PitchClass? {
        midiNotes(tuning: tuning).min().map { PitchClass($0) }
    }

    /// Moves the whole shape up the neck. Open strings become fretted, so this
    /// is only valid for movable shapes with no open strings.
    public func transposed(by semitones: Int) -> Voicing {
        Voicing(
            frets: frets.map { $0.map { $0 + semitones } },
            fingers: fingers,
            barre: barre.map {
                Barre(fret: $0.fret + semitones, fromString: $0.fromString, toString: $0.toString)
            }
        )
    }

    /// True when no string is played open, so the shape can slide up the neck.
    public var isMovable: Bool {
        !frets.contains { $0 == 0 }
    }
}
