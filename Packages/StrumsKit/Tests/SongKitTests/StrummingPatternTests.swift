import ChordKit
import Testing
@testable import SongKit

@Suite("Strumming pattern notation")
struct StrummingPatternTests {
    @Test("Each character becomes one subdivision")
    func characterPerStep() throws {
        let pattern = try #require(
            StrummingPattern(id: "t", name: "Test", notation: "D-DU-UDU")
        )
        #expect(pattern.steps.count == 8)
        #expect(pattern.beatsPerCycle == 4.0)
    }

    @Test("Spaces group for readability without affecting timing")
    func spacesIgnored() throws {
        let spaced = try #require(StrummingPattern(id: "a", name: "A", notation: "D- DU -UDU"))
        let tight = try #require(StrummingPattern(id: "b", name: "B", notation: "D-DU-UDU"))
        #expect(spaced.steps == tight.steps)
    }

    @Test("Case distinguishes accented from unaccented strums")
    func accents() throws {
        let pattern = try #require(StrummingPattern(id: "t", name: "T", notation: "Dd Uu"))
        #expect(pattern.steps[0] == StrumStep(direction: .down, accent: true))
        #expect(pattern.steps[1] == StrumStep(direction: .down, accent: false))
        #expect(pattern.steps[2] == StrumStep(direction: .up, accent: true))
        #expect(pattern.steps[3] == StrumStep(direction: .up, accent: false))
    }

    @Test("Rests are steps, not gaps")
    func restsOccupySubdivisions() throws {
        // The strumming hand keeps moving through a rest; only contact is
        // skipped. If rests collapsed, every later step would shift early.
        let pattern = try #require(StrummingPattern(id: "t", name: "T", notation: "D---D---"))
        #expect(pattern.steps.count == 8)
        #expect(pattern.beatOffset(ofStep: 4) == 2.0)
        #expect(pattern.steps.filter(\.isSounded).count == 2)
    }

    @Test("Muted chucks parse as their own direction")
    func mutes() throws {
        let pattern = try #require(StrummingPattern(id: "t", name: "T", notation: "D-X-"))
        #expect(pattern.steps[2].direction == .mute)
        #expect(pattern.steps[2].isSounded)
    }

    @Test("Sixteenth patterns halve the beat offsets")
    func subdivisionAffectsTiming() throws {
        let pattern = try #require(
            StrummingPattern(id: "t", name: "T", notation: "DUDUDUDU", subdivision: 4)
        )
        #expect(pattern.beatsPerCycle == 2.0)
        #expect(pattern.beatOffset(ofStep: 4) == 1.0)
    }

    @Test("Notation round-trips")
    func roundTrip() throws {
        for notation in ["D-DU-UDU", "DUDUDUDU", "D-X-D-X-", "dddd"] {
            let pattern = try #require(StrummingPattern(id: "t", name: "T", notation: notation))
            #expect(pattern.notation == notation)
        }
    }

    @Test("Unknown characters are rejected rather than dropped")
    func rejectsGarbage() {
        #expect(StrummingPattern(id: "t", name: "T", notation: "D-Q-") == nil)
        #expect(StrummingPattern(id: "t", name: "T", notation: "") == nil)
        #expect(StrummingPattern(id: "t", name: "T", notation: "   ") == nil)
        #expect(StrummingPattern(id: "t", name: "T", notation: "DUDU", subdivision: 0) == nil)
    }

    @Test("Every built-in pattern parses and spans whole beats")
    func builtInsAreValid() {
        #expect(!StrummingPattern.builtIn.isEmpty)
        for pattern in StrummingPattern.builtIn {
            #expect(pattern.beatsPerCycle > 0, "\(pattern.name) has no length")
            #expect(
                pattern.beatsPerCycle == pattern.beatsPerCycle.rounded(),
                "\(pattern.name) spans \(pattern.beatsPerCycle) beats, which will not tile a bar"
            )
        }
    }

    @Test("Built-ins are addressable by id")
    func builtInLookup() {
        #expect(StrummingPattern.builtIn(id: "old-faithful") != nil)
        #expect(StrummingPattern.builtIn(id: "nonexistent") == nil)
    }
}
