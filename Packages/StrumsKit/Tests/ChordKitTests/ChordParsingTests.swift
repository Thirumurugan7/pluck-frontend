import Testing
@testable import ChordKit

@Suite("Pitch classes")
struct PitchClassTests {
    @Test("Note names round-trip")
    func roundTrip() {
        for name in ["C", "D", "E", "F", "G", "A", "B"] {
            #expect(PitchClass(name: name)?.name() == name)
        }
    }

    @Test("Accidentals resolve to the same pitch class")
    func enharmonics() {
        #expect(PitchClass(name: "C#") == PitchClass(name: "Db"))
        #expect(PitchClass(name: "E#") == PitchClass(name: "F"))
        #expect(PitchClass(name: "Cb") == PitchClass(name: "B"))
        #expect(PitchClass(name: "F##") == PitchClass(name: "G"))
    }

    @Test("Transposition wraps within the octave")
    func wrapping() {
        #expect(PitchClass.b.transposed(by: 1) == .c)
        #expect(PitchClass.c.transposed(by: -1) == PitchClass(name: "B"))
        #expect(PitchClass.c.transposed(by: 12) == .c)
        #expect(PitchClass.c.transposed(by: -25) == PitchClass(name: "B"))
    }

    @Test("Flat spelling is available for readability")
    func flatSpelling() {
        #expect(PitchClass(10).name(preferFlats: true) == "Bb")
        #expect(PitchClass(10).name(preferFlats: false) == "A#")
    }

    @Test("Invalid names are rejected")
    func rejectsGarbage() {
        #expect(PitchClass(name: "") == nil)
        #expect(PitchClass(name: "H") == nil)
        #expect(PitchClass(name: "Cx") == nil)
    }
}

@Suite("Chord symbols")
struct ChordSymbolTests {
    @Test("Bare letters parse as major triads")
    func majorTriads() throws {
        let chord = try #require(Chord(symbol: "C"))
        #expect(chord.root == .c)
        #expect(chord.quality == .major)
        #expect(chord.bass == nil)
    }

    @Test(
        "Common chart symbols parse to the right quality",
        arguments: [
            ("Am", ChordQuality.minor),
            ("A7", .dominant7),
            ("Amaj7", .major7),
            ("Am7", .minor7),
            ("Am7b5", .minor7flat5),
            ("Adim", .diminished),
            ("Adim7", .diminished7),
            ("Aaug", .augmented),
            ("Asus2", .sus2),
            ("Asus4", .sus4),
            ("A7sus4", .dominant7sus4),
            ("Aadd9", .add9),
            ("A6", .sixth),
            ("Am6", .minor6),
            ("A9", .ninth),
        ]
    )
    func qualities(symbol: String, expected: ChordQuality) throws {
        let chord = try #require(Chord(symbol: symbol), "failed to parse \(symbol)")
        #expect(chord.quality == expected)
        #expect(chord.root == .a)
    }

    @Test("Longest quality token wins over its prefixes")
    func greedyParsing() throws {
        // "maj7" must not be read as "maj", and "m7b5" must not be read as "m7".
        #expect(try #require(Chord(symbol: "Cmaj7")).quality == .major7)
        #expect(try #require(Chord(symbol: "Cm7b5")).quality == .minor7flat5)
        #expect(try #require(Chord(symbol: "C7sus4")).quality == .dominant7sus4)
        #expect(try #require(Chord(symbol: "Cdim7")).quality == .diminished7)
    }

    @Test("Accidental roots parse before the quality suffix")
    func accidentalRoots() throws {
        let bFlatMinor = try #require(Chord(symbol: "Bbm"))
        #expect(bFlatMinor.root == PitchClass(name: "Bb"))
        #expect(bFlatMinor.quality == .minor)

        let fSharpMinor7 = try #require(Chord(symbol: "F#m7"))
        #expect(fSharpMinor7.root == PitchClass(name: "F#"))
        #expect(fSharpMinor7.quality == .minor7)
    }

    @Test("Slash chords keep their bass note")
    func slashChords() throws {
        let chord = try #require(Chord(symbol: "D/F#"))
        #expect(chord.root == .d)
        #expect(chord.quality == .major)
        #expect(chord.bass == PitchClass(name: "F#"))
        #expect(chord.name() == "D/F#")
    }

    @Test("A slash bass equal to the root is not a slash chord")
    func redundantBass() throws {
        let chord = try #require(Chord(symbol: "C/C"))
        #expect(chord.bass == nil)
        #expect(chord.name() == "C")
    }

    @Test("Symbols round-trip through their printed name")
    func nameRoundTrip() throws {
        for symbol in ["C", "Am", "F#m7", "Bmaj7", "D/F#", "Gsus4", "Edim7"] {
            let chord = try #require(Chord(symbol: symbol))
            #expect(chord.name() == symbol)
        }
    }

    @Test("Unparseable symbols return nil rather than guessing")
    func rejectsGarbage() {
        #expect(Chord(symbol: "") == nil)
        #expect(Chord(symbol: "H") == nil)
        #expect(Chord(symbol: "Cwhat") == nil)
        #expect(Chord(symbol: "Am/") == nil)
    }
}

@Suite("Chord content")
struct ChordContentTests {
    @Test("Triads contain the expected pitch classes")
    func triads() throws {
        let c = try #require(Chord(symbol: "C"))
        #expect(c.pitchClasses == [.c, .e, .g])

        let am = try #require(Chord(symbol: "Am"))
        #expect(am.pitchClasses == [.a, .c, .e])
    }

    @Test("Sevenths add the correct fourth tone")
    func sevenths() throws {
        let g7 = try #require(Chord(symbol: "G7"))
        #expect(g7.pitchClasses == [.g, .b, .d, .f])
    }

    @Test("A slash bass outside the chord is prepended")
    func slashBassAdded() throws {
        let dOverFSharp = try #require(Chord(symbol: "D/F#"))
        // F# is the third of D, already present — no extra tone.
        #expect(dOverFSharp.pitchClasses.count == 3)

        let cOverB = try #require(Chord(symbol: "C/B"))
        #expect(cOverB.pitchClasses.first == .b)
        #expect(cOverB.pitchClasses.count == 4)
    }

    @Test("Transposing a chord moves root and bass together")
    func transposition() throws {
        let chord = try #require(Chord(symbol: "D/F#")).transposed(by: 2)
        #expect(chord.name() == "E/G#")
    }

    @Test("Transposing by an octave is identity")
    func octaveIdentity() throws {
        let chord = try #require(Chord(symbol: "F#m7"))
        #expect(chord.transposed(by: 12) == chord)
    }
}
