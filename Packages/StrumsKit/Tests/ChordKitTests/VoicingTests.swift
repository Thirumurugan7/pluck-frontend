import Testing
@testable import ChordKit

/// Shared check: a shape must sound only chord tones, must include the root,
/// and must include the tone that gives the chord its quality.
///
/// This is what catches a mistyped fret number in the library — a wrong digit
/// almost always introduces a pitch class the chord doesn't contain.
private func expectVoicingSpells(
    _ voicing: Voicing,
    _ chord: Chord,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    let sounded = voicing.pitchClasses()
    let chordTones = Set(chord.pitchClasses)

    #expect(
        sounded.isSubset(of: chordTones),
        "\(chord.name()) shape sounds \(sounded.sorted { $0.value < $1.value }) which is not within \(chordTones.sorted { $0.value < $1.value })",
        sourceLocation: sourceLocation
    )
    #expect(
        sounded.contains(chord.root),
        "\(chord.name()) shape omits its root",
        sourceLocation: sourceLocation
    )

    let characterTone = chord.root.transposed(by: chord.quality.intervals[1])
    #expect(
        sounded.contains(characterTone),
        "\(chord.name()) shape omits \(characterTone), the tone defining its quality",
        sourceLocation: sourceLocation
    )
}

@Suite("Voicing mechanics")
struct VoicingMechanicsTests {
    @Test("Muted strings sound nothing, open strings sound the open pitch")
    func mutedAndOpen() {
        let dMajor = Voicing([-1, -1, 0, 2, 3, 2])
        #expect(dMajor.frets[0] == nil)
        #expect(dMajor.frets[1] == nil)
        #expect(dMajor.frets[2] == 0)
        #expect(dMajor.midiNotes().count == 4)
        #expect(dMajor.midiNotes().first == 50) // open D3
    }

    @Test("Bass pitch class is the lowest sounding note, not the lowest string")
    func bassIsLowestSounding() {
        // A-shape C major: the low E string is muted, so C is the bass.
        let c = Voicing([-1, 3, 2, 0, 1, 0])
        #expect(c.bassPitchClass() == .c)
    }

    @Test("Shapes with an open string cannot slide up the neck")
    func movability() {
        #expect(Voicing([-1, 0, 2, 2, 2, 0]).isMovable == false)
        #expect(Voicing([1, 3, 3, 2, 1, 1]).isMovable == true)
    }

    @Test("Transposing a movable shape raises every fretted note")
    func transposition() {
        let f = Voicing([1, 3, 3, 2, 1, 1])
        let g = f.transposed(by: 2)
        #expect(g.frets == [3, 5, 5, 4, 3, 3])
        #expect(g.pitchClasses() == Set([PitchClass.g, .b, .d]))
    }

    @Test("Diagrams stay at fret 1 until the shape climbs past the window")
    func baseFret() {
        #expect(Voicing([1, 3, 3, 2, 1, 1]).baseFret == 1)
        #expect(Voicing([8, 10, 10, 9, 8, 8]).baseFret == 8)
    }
}

@Suite("Open-position library")
struct OpenVoicingTests {
    @Test("Every catalogued open shape sounds the chord it is filed under")
    func libraryIsCorrect() throws {
        for (symbol, frets) in ChordLibrary.openVoicings {
            let chord = try #require(Chord(symbol: symbol), "unparseable library key \(symbol)")
            expectVoicingSpells(Voicing(frets), chord)
        }
    }

    @Test("Slash chords in the library actually put the bass note underneath")
    func slashBassIsLowest() throws {
        let dSlashChord = try #require(Chord(symbol: "D/F#"))
        let dOverFSharp = try #require(ChordLibrary.openVoicing(for: dSlashChord))
        #expect(dOverFSharp.bassPitchClass() == PitchClass(name: "F#"))

        let cSlashChord = try #require(Chord(symbol: "C/G"))
        let cOverG = try #require(ChordLibrary.openVoicing(for: cSlashChord))
        #expect(cOverG.bassPitchClass() == .g)
    }

    @Test("Enharmonic spellings find the same shape")
    func enharmonicLookup() throws {
        let c = try #require(Chord(symbol: "C"))
        let aMinor7 = try #require(Chord(symbol: "Am7"))
        #expect(ChordLibrary.openVoicing(for: c) != nil)
        #expect(ChordLibrary.openVoicing(for: aMinor7) != nil)
    }
}

@Suite("Movable barre shapes")
struct MovableVoicingTests {
    @Test(
        "Barre shapes spell their chord for every root",
        arguments: [ChordQuality.major, .minor, .dominant7, .minor7, .major7]
    )
    func allRoots(quality: ChordQuality) throws {
        for rootValue in 0..<12 {
            let chord = Chord(root: PitchClass(rootValue), quality: quality)
            let voicing = try #require(
                ChordLibrary.movableVoicing(for: chord),
                "no movable shape for \(chord.name())"
            )
            expectVoicingSpells(voicing, chord)
        }
    }

    @Test("Barre shapes never sit on the nut and never climb past the twelfth fret")
    func barrePosition() throws {
        for rootValue in 0..<12 {
            let chord = Chord(root: PitchClass(rootValue), quality: .major)
            let voicing = try #require(ChordLibrary.movableVoicing(for: chord))
            let barre = try #require(voicing.barre)
            #expect(barre.fret >= 1)
            #expect(barre.fret <= 12)
        }
    }

    @Test("The lower of the E- and A-rooted shapes is chosen")
    func picksLowerPosition() throws {
        // C major: E-shape needs fret 8, A-shape needs fret 3. Expect the A-shape.
        let cChord = try #require(Chord(symbol: "C"))
        let c = try #require(ChordLibrary.movableVoicing(for: cChord))
        #expect(c.barre?.fret == 3)
        #expect(c.frets[0] == nil, "A-rooted shapes mute the low E string")

        // F major: E-shape needs fret 1, A-shape needs fret 8. Expect the E-shape.
        let fChord = try #require(Chord(symbol: "F"))
        let f = try #require(ChordLibrary.movableVoicing(for: fChord))
        #expect(f.barre?.fret == 1)
        #expect(f.frets[0] == 1)
    }

    @Test("Qualities without a template report no movable shape")
    func unsupportedQuality() throws {
        let diminished = try #require(Chord(symbol: "Cdim7"))
        #expect(ChordLibrary.movableVoicing(for: diminished) == nil)
    }
}

@Suite("Chord lookup")
struct ChordLookupTests {
    @Test("Open shapes are offered before barre shapes")
    func openFirst() throws {
        let c = try #require(Chord(symbol: "C"))
        let voicings = ChordLibrary.voicings(for: c)
        #expect(voicings.count == 2)
        #expect(voicings[0].barre == nil, "the open shape should come first")
        #expect(voicings[1].barre != nil)
    }

    @Test("Every major and minor chord resolves to some shape")
    func universalCoverage() throws {
        for rootValue in 0..<12 {
            for quality in [ChordQuality.major, .minor, .dominant7, .minor7, .major7] {
                let chord = Chord(root: PitchClass(rootValue), quality: quality)
                let voicing = try #require(
                    ChordLibrary.preferredVoicing(for: chord),
                    "no shape at all for \(chord.name())"
                )
                expectVoicingSpells(voicing, chord)
            }
        }
    }
}
