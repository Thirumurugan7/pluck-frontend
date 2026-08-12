import ChordKit
import Foundation
import Testing
@testable import SongKit

private func chord(_ symbol: String) -> Chord {
    guard let chord = Chord(symbol: symbol) else { fatalError("bad fixture chord \(symbol)") }
    return chord
}

/// Two sections. Verse: | C | G Am |   Chorus: | F | C |
private func fixture() -> Song {
    Song(
        id: "edit-fixture",
        title: "Fixture",
        artist: "Test",
        tempo: 120,
        sections: [
            Section(
                name: "Verse",
                kind: .verse,
                bars: [
                    .whole(chord("C"), beats: 4),
                    .split(chord("G"), chord("Am"), beats: 4),
                ]
            ),
            Section(
                name: "Chorus",
                kind: .chorus,
                bars: [
                    .whole(chord("F"), beats: 4),
                    .whole(chord("C"), beats: 4),
                ]
            ),
        ]
    )
}

/// Every bar must be exactly filled, with no gaps and no overlap. Checked after
/// each edit, because a chart that does not tile is one the compiler will
/// silently mistime.
private func expectBarsTile(_ song: Song, sourceLocation: SourceLocation = #_sourceLocation) {
    for (sectionIndex, section) in song.sections.enumerated() {
        for (barIndex, bar) in section.bars.enumerated() {
            #expect(!bar.chords.isEmpty, "empty bar at \(sectionIndex)/\(barIndex)", sourceLocation: sourceLocation)
            var expected = 0.0
            for slot in bar.chords {
                #expect(
                    abs(slot.startBeat - expected) < 1e-9,
                    "gap at \(sectionIndex)/\(barIndex): expected \(expected), got \(slot.startBeat)",
                    sourceLocation: sourceLocation
                )
                expected += slot.durationBeats
            }
            #expect(
                abs(expected - song.beatsPerBar) < 1e-9,
                "bar \(sectionIndex)/\(barIndex) sums to \(expected), not \(song.beatsPerBar)",
                sourceLocation: sourceLocation
            )
        }
    }
}

@Suite("Chart editing")
struct ChartEditingTests {

    @Test("Reading a chord by address")
    func addressing() {
        let song = fixture()
        #expect(song.chord(at: ChordAddress(section: 0, bar: 0, slot: 0))?.name() == "C")
        #expect(song.chord(at: ChordAddress(section: 0, bar: 1, slot: 1))?.name() == "Am")
        #expect(song.chord(at: ChordAddress(section: 9, bar: 0, slot: 0)) == nil)
    }

    @Test("Replacing a chord leaves its timing untouched")
    func replaceOne() {
        let address = ChordAddress(section: 0, bar: 1, slot: 1)
        let edited = fixture().replacingChord(at: address, with: chord("F"))

        #expect(edited.chord(at: address)?.name() == "F")
        #expect(edited.sections[0].bars[1].chords[1].startBeat == 2)
        #expect(edited.sections[0].bars[1].chords[0].chord.name() == "G", "neighbours untouched")
        expectBarsTile(edited)
    }

    @Test("Replacing all occurrences reaches every section")
    func replaceAll() {
        // C appears in the verse and again in the chorus. A recogniser that
        // mistakes a chord mistakes it everywhere, so one action fixes both.
        let edited = fixture().replacingAllOccurrences(of: chord("C"), with: chord("Am"))

        #expect(edited.chord(at: ChordAddress(section: 0, bar: 0, slot: 0))?.name() == "Am")
        #expect(edited.chord(at: ChordAddress(section: 1, bar: 1, slot: 0))?.name() == "Am")
        #expect(edited.chord(at: ChordAddress(section: 1, bar: 0, slot: 0))?.name() == "F", "others left alone")
        expectBarsTile(edited)
    }

    @Test("Inserting splits the slot in half")
    func insert() {
        let edited = fixture().insertingChord(
            chord("E"),
            after: ChordAddress(section: 0, bar: 0, slot: 0)
        )
        let bar = edited.sections[0].bars[0]

        #expect(bar.chords.count == 2)
        #expect(bar.chords[0].chord.name() == "C")
        #expect(bar.chords[0].durationBeats == 2)
        #expect(bar.chords[1].chord.name() == "E")
        #expect(bar.chords[1].startBeat == 2)
        expectBarsTile(edited)
    }

    @Test("A slot too short to split is left alone")
    func insertRefusedWhenTooShort() {
        var song = fixture()
        // Chop a bar down until the slots are tiny.
        song = song.insertingChord(chord("E"), after: ChordAddress(section: 0, bar: 0, slot: 0))
        song = song.insertingChord(chord("D"), after: ChordAddress(section: 0, bar: 0, slot: 0))
        song = song.insertingChord(chord("A"), after: ChordAddress(section: 0, bar: 0, slot: 0))
        song = song.insertingChord(chord("B"), after: ChordAddress(section: 0, bar: 0, slot: 0))
        let before = song.sections[0].bars[0].chords.count

        // The slot is now 0.25 beats; splitting again would make it ungrabbable.
        let after = song.insertingChord(chord("F"), after: ChordAddress(section: 0, bar: 0, slot: 0))
        #expect(after.sections[0].bars[0].chords.count == before)
        expectBarsTile(after)
    }

    @Test("Removing a chord gives its time to the bar")
    func remove() {
        let edited = fixture().removingChord(at: ChordAddress(section: 0, bar: 1, slot: 1))
        let bar = edited.sections[0].bars[1]

        #expect(bar.chords.count == 1)
        #expect(bar.chords[0].chord.name() == "G")
        #expect(bar.chords[0].durationBeats == 4, "the survivor fills the bar")
        expectBarsTile(edited)
    }

    @Test("The only chord in a bar cannot be removed")
    func cannotEmptyABar() {
        // A bar with nothing in it has no meaning, and the chart would compile
        // to silence with no indication why.
        let edited = fixture().removingChord(at: ChordAddress(section: 0, bar: 0, slot: 0))
        #expect(edited.sections[0].bars[0].chords.count == 1)
        expectBarsTile(edited)
    }

    @Test("Removing the first chord promotes the next to the downbeat")
    func removeFirst() {
        let edited = fixture().removingChord(at: ChordAddress(section: 0, bar: 1, slot: 0))
        let bar = edited.sections[0].bars[1]

        #expect(bar.chords[0].chord.name() == "Am")
        #expect(bar.chords[0].startBeat == 0, "a bar must start on a chord")
        expectBarsTile(edited)
    }

    @Test("Dragging a chord retimes it and its neighbour")
    func move() {
        let edited = fixture().movingChord(
            at: ChordAddress(section: 0, bar: 1, slot: 1),
            toStartBeat: 3
        )
        let bar = edited.sections[0].bars[1]

        #expect(bar.chords[0].durationBeats == 3, "the earlier chord grows")
        #expect(bar.chords[1].startBeat == 3)
        #expect(bar.chords[1].durationBeats == 1)
        expectBarsTile(edited)
    }

    @Test("The chord opening a bar stays on the downbeat")
    func cannotMoveFirstChord() {
        let edited = fixture().movingChord(
            at: ChordAddress(section: 0, bar: 0, slot: 0),
            toStartBeat: 2
        )
        #expect(edited.sections[0].bars[0].chords[0].startBeat == 0)
        expectBarsTile(edited)
    }

    @Test("Dragging past the bar line is clamped inside it")
    func moveClamped() {
        let edited = fixture().movingChord(
            at: ChordAddress(section: 0, bar: 1, slot: 1),
            toStartBeat: 99
        )
        let bar = edited.sections[0].bars[1]
        #expect(bar.chords[1].startBeat < 4)
        expectBarsTile(edited)
    }

    @Test("Editing marks the chart as corrected, but never demotes an authored one")
    func provenance() {
        let generated = Song(
            id: "g", title: "G", artist: "T", tempo: 120,
            sections: fixture().sections,
            provenance: .generated
        )
        let edited = generated.replacingAllOccurrences(of: chord("C"), with: chord("D"))
        #expect(edited.provenance == .corrected)

        let authored = fixture().replacingAllOccurrences(of: chord("C"), with: chord("D"))
        #expect(authored.provenance == .authored, "a hand-written chart stays authored")
    }

    @Test("Distinct chords are listed once, in the order they appear")
    func distinctChords() {
        #expect(fixture().distinctChords.map { $0.name() } == ["C", "G", "Am", "F"])
    }

    @Test("Addresses line up with the compiled chord changes")
    func addressesMatchTimeline() {
        // This pairing is what lets the editor get from a badge on screen back
        // to the chord in the chart. If the compiler ever emitted changes in a
        // different order, the editor would quietly edit the wrong chord.
        let song = fixture()
        let addresses = song.chordAddresses
        let changes = TimelineCompiler.compile(song).chordChanges

        #expect(addresses.count == changes.count)
        for (address, change) in zip(addresses, changes) {
            #expect(
                song.chord(at: address) == change.sounding,
                "address \(address) holds \(String(describing: song.chord(at: address))) but the timeline reported \(change.sounding.name())"
            )
        }
    }

    @Test("Addressing survives edits that change the shape of a bar")
    func addressesSurviveEdits() {
        var song = fixture()
        song = song.insertingChord(chord("E"), after: ChordAddress(section: 0, bar: 0, slot: 0))
        song = song.removingChord(at: ChordAddress(section: 1, bar: 0, slot: 0))

        let addresses = song.chordAddresses
        let changes = TimelineCompiler.compile(song).chordChanges
        #expect(addresses.count == changes.count)
        for (address, change) in zip(addresses, changes) {
            #expect(song.chord(at: address) == change.sounding)
        }
    }

    @Test("A sequence of edits keeps every bar exactly full")
    func editsCompose() {
        var song = fixture()
        song = song.insertingChord(chord("D"), after: ChordAddress(section: 0, bar: 0, slot: 0))
        song = song.movingChord(at: ChordAddress(section: 0, bar: 0, slot: 1), toStartBeat: 1)
        song = song.replacingAllOccurrences(of: chord("C"), with: chord("Em"))
        song = song.removingChord(at: ChordAddress(section: 0, bar: 1, slot: 1))
        expectBarsTile(song)

        // And the result still compiles to a sane timeline.
        let timeline = TimelineCompiler.compile(song)
        #expect(!timeline.chordChanges.isEmpty)
        for (earlier, later) in zip(timeline.events, timeline.events.dropFirst()) {
            #expect(earlier.time <= later.time)
        }
    }
}
