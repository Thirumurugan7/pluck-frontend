import Foundation

/// Fretboard shapes for chords.
///
/// Two sources, in priority order: hand-picked open-position shapes that
/// guitarists actually use, and movable barre shapes derived by sliding a
/// template up the neck. The second source means `voicings(for:)` can answer
/// for any root — a chart is never left without a diagram to draw.
public enum ChordLibrary {

    // MARK: - Movable shapes

    /// A barre template, expressed relative to the barre fret.
    struct MovableShape: Sendable {
        let relativeFrets: [Int?]
        /// String carrying the root, which fixes where the shape sits.
        let rootString: Int
        /// Strings the barre spans.
        let barreRange: ClosedRange<Int>

        func voicing(barreFret: Int) -> Voicing {
            Voicing(
                frets: relativeFrets.map { $0.map { $0 + barreFret } },
                barre: Voicing.Barre(
                    fret: barreFret,
                    fromString: barreRange.lowerBound,
                    toString: barreRange.upperBound
                )
            )
        }
    }

    /// Shapes rooted on the low E string.
    static let eShapes: [ChordQuality: MovableShape] = [
        .major: MovableShape(relativeFrets: [0, 2, 2, 1, 0, 0], rootString: 0, barreRange: 0...5),
        .minor: MovableShape(relativeFrets: [0, 2, 2, 0, 0, 0], rootString: 0, barreRange: 0...5),
        .dominant7: MovableShape(relativeFrets: [0, 2, 0, 1, 0, 0], rootString: 0, barreRange: 0...5),
        .minor7: MovableShape(relativeFrets: [0, 2, 0, 0, 0, 0], rootString: 0, barreRange: 0...5),
        .major7: MovableShape(relativeFrets: [0, 2, 1, 1, 0, 0], rootString: 0, barreRange: 0...5),
    ]

    /// Shapes rooted on the A string.
    static let aShapes: [ChordQuality: MovableShape] = [
        .major: MovableShape(relativeFrets: [nil, 0, 2, 2, 2, 0], rootString: 1, barreRange: 1...5),
        .minor: MovableShape(relativeFrets: [nil, 0, 2, 2, 1, 0], rootString: 1, barreRange: 1...5),
        .dominant7: MovableShape(relativeFrets: [nil, 0, 2, 0, 2, 0], rootString: 1, barreRange: 1...5),
        .minor7: MovableShape(relativeFrets: [nil, 0, 2, 0, 1, 0], rootString: 1, barreRange: 1...5),
        .major7: MovableShape(relativeFrets: [nil, 0, 2, 1, 2, 0], rootString: 1, barreRange: 1...5),
    ]

    /// Builds a barre voicing for any chord whose quality has a template.
    ///
    /// Picks whichever of the E- and A-rooted shapes sits lower on the neck,
    /// which is how a player would choose. Barres at fret 0 are skipped —
    /// that position is an open chord and lives in the open library.
    public static func movableVoicing(for chord: Chord, tuning: Tuning = .standard) -> Voicing? {
        var candidates: [(fret: Int, voicing: Voicing)] = []

        if let shape = eShapes[chord.quality] {
            let openRoot = PitchClass(tuning.openStrings[shape.rootString])
            var fret = (chord.root.value - openRoot.value + 12) % 12
            if fret == 0 { fret = 12 }
            candidates.append((fret, shape.voicing(barreFret: fret)))
        }
        if let shape = aShapes[chord.quality] {
            let openRoot = PitchClass(tuning.openStrings[shape.rootString])
            var fret = (chord.root.value - openRoot.value + 12) % 12
            if fret == 0 { fret = 12 }
            candidates.append((fret, shape.voicing(barreFret: fret)))
        }

        return candidates.min { $0.fret < $1.fret }?.voicing
    }

    // MARK: - Open shapes

    /// Open-position shapes, keyed by printed chord name. Verified in tests to
    /// sound the chord they claim.
    static let openVoicings: [String: [Int]] = [
        // Major triads
        "C": [-1, 3, 2, 0, 1, 0],
        "A": [-1, 0, 2, 2, 2, 0],
        "G": [3, 2, 0, 0, 0, 3],
        "E": [0, 2, 2, 1, 0, 0],
        "D": [-1, -1, 0, 2, 3, 2],
        "F": [1, 3, 3, 2, 1, 1],

        // Minor triads
        "Am": [-1, 0, 2, 2, 1, 0],
        "Em": [0, 2, 2, 0, 0, 0],
        "Dm": [-1, -1, 0, 2, 3, 1],

        // Dominant sevenths
        "A7": [-1, 0, 2, 0, 2, 0],
        "E7": [0, 2, 0, 1, 0, 0],
        "D7": [-1, -1, 0, 2, 1, 2],
        "G7": [3, 2, 0, 0, 0, 1],
        "C7": [-1, 3, 2, 3, 1, 0],
        "B7": [-1, 2, 1, 2, 0, 2],

        // Minor sevenths
        "Am7": [-1, 0, 2, 0, 1, 0],
        "Em7": [0, 2, 2, 0, 3, 0],
        "Dm7": [-1, -1, 0, 2, 1, 1],

        // Major sevenths
        "Cmaj7": [-1, 3, 2, 0, 0, 0],
        "Fmaj7": [-1, -1, 3, 2, 1, 0],

        // Suspensions
        "Gsus4": [3, 3, 0, 0, 1, 3],
        "Dsus4": [-1, -1, 0, 2, 3, 3],
        "Dsus2": [-1, -1, 0, 2, 3, 0],
        "Asus2": [-1, 0, 2, 2, 0, 0],
        "Asus4": [-1, 0, 2, 2, 3, 0],

        // Slash chords common in open position
        "D/F#": [2, -1, 0, 2, 3, 2],
        "C/G": [3, 3, 2, 0, 1, 0],
    ]

    /// The open-position shape for a chord, if one is catalogued.
    public static func openVoicing(for chord: Chord) -> Voicing? {
        // Try both spellings so Bb and A# find the same entry.
        for preferFlats in [false, true] {
            if let frets = openVoicings[chord.name(preferFlats: preferFlats)] {
                return Voicing(frets)
            }
        }
        return nil
    }

    // MARK: - Lookup

    /// All known shapes for a chord, easiest first.
    ///
    /// Open shapes come first because they are what a learner should reach for;
    /// the barre shape is included as the movable alternative.
    public static func voicings(for chord: Chord, tuning: Tuning = .standard) -> [Voicing] {
        var result: [Voicing] = []
        if let open = openVoicing(for: chord) {
            result.append(open)
        }
        if let movable = movableVoicing(for: chord, tuning: tuning) {
            result.append(movable)
        }
        return result
    }

    /// The shape to show by default for a chord, or `nil` if the quality has
    /// neither a catalogued open shape nor a movable template.
    public static func preferredVoicing(for chord: Chord, tuning: Tuning = .standard) -> Voicing? {
        voicings(for: chord, tuning: tuning).first
    }
}
