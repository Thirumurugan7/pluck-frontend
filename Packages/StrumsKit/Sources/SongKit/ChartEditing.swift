import ChordKit
import Foundation

/// Points at one chord in a chart.
public struct ChordAddress: Hashable, Sendable, Codable, Identifiable {
    public let section: Int
    public let bar: Int
    public let slot: Int

    public init(section: Int, bar: Int, slot: Int) {
        self.section = section
        self.bar = bar
        self.slot = slot
    }

    /// Identity is the position itself, so presenting an editor keyed on an
    /// address swaps content when the selection moves.
    public var id: String { "\(section).\(bar).\(slot)" }
}

extension Bar {
    /// Re-derives every slot's duration from the gaps between start beats.
    ///
    /// Editing operations only ever move or replace chords; letting this
    /// recompute the durations afterwards means no operation has to reason
    /// about keeping a bar exactly full, and none of them can leave a hole.
    func normalised(beatsPerBar: Double) -> Bar {
        let ordered = chords
            .sorted { $0.startBeat < $1.startBeat }
            .filter { $0.startBeat < beatsPerBar }
        guard !ordered.isEmpty else { return self }

        let rebuilt = ordered.enumerated().map { index, slot -> ChordSlot in
            let next = index + 1 < ordered.count ? ordered[index + 1].startBeat : beatsPerBar
            return ChordSlot(
                chord: slot.chord,
                startBeat: slot.startBeat,
                durationBeats: max(0.001, next - slot.startBeat)
            )
        }
        return Bar(chords: rebuilt)
    }
}

extension Song {

    public var beatsPerBar: Double { Double(timeSignature.beatsPerBar) }

    public func chord(at address: ChordAddress) -> Chord? {
        guard
            sections.indices.contains(address.section),
            sections[address.section].bars.indices.contains(address.bar),
            sections[address.section].bars[address.bar].chords.indices.contains(address.slot)
        else { return nil }
        return sections[address.section].bars[address.bar].chords[address.slot].chord
    }

    /// Applies `transform` to one bar and rebuilds the song around it.
    private func updatingBar(
        section sectionIndex: Int,
        bar barIndex: Int,
        _ transform: (Bar) -> Bar
    ) -> Song {
        guard
            sections.indices.contains(sectionIndex),
            sections[sectionIndex].bars.indices.contains(barIndex)
        else { return self }

        var newSections = sections
        var bars = newSections[sectionIndex].bars
        bars[barIndex] = transform(bars[barIndex]).normalised(beatsPerBar: beatsPerBar)

        let old = newSections[sectionIndex]
        newSections[sectionIndex] = Section(
            name: old.name,
            kind: old.kind,
            bars: bars,
            strummingPatternID: old.strummingPatternID,
            lyrics: old.lyrics
        )
        return replacingSections(newSections)
    }

    private func replacingSections(_ newSections: [Section]) -> Song {
        Song(
            id: id,
            title: title,
            artist: artist,
            tempo: tempo,
            timeSignature: timeSignature,
            capo: capo,
            sections: newSections,
            // Any edit makes this a corrected chart rather than whatever it was.
            provenance: provenance == .authored ? .authored : .corrected
        )
    }

    /// Changes one chord, leaving its timing alone.
    public func replacingChord(at address: ChordAddress, with chord: Chord) -> Song {
        updatingBar(section: address.section, bar: address.bar) { bar in
            guard bar.chords.indices.contains(address.slot) else { return bar }
            var slots = bar.chords
            let old = slots[address.slot]
            slots[address.slot] = ChordSlot(
                chord: chord,
                startBeat: old.startBeat,
                durationBeats: old.durationBeats
            )
            return Bar(chords: slots)
        }
    }

    /// Changes every instance of a chord across the whole chart.
    ///
    /// A recogniser that gets a chord wrong gets it wrong everywhere it
    /// appears, so fixing one and fixing all are genuinely different actions
    /// and the editor offers both.
    public func replacingAllOccurrences(of old: Chord, with new: Chord) -> Song {
        let newSections = sections.map { section in
            Section(
                name: section.name,
                kind: section.kind,
                bars: section.bars.map { bar in
                    Bar(chords: bar.chords.map { slot in
                        slot.chord == old
                            ? ChordSlot(
                                chord: new,
                                startBeat: slot.startBeat,
                                durationBeats: slot.durationBeats
                            )
                            : slot
                    })
                },
                strummingPatternID: section.strummingPatternID,
                lyrics: section.lyrics
            )
        }
        return replacingSections(newSections)
    }

    /// Splits a slot, putting `chord` in the second half.
    public func insertingChord(_ chord: Chord, after address: ChordAddress) -> Song {
        updatingBar(section: address.section, bar: address.bar) { bar in
            guard bar.chords.indices.contains(address.slot) else { return bar }
            let target = bar.chords[address.slot]
            // Too short to split usefully: leave it rather than create a slot
            // no one can see or grab.
            guard target.durationBeats > 0.25 else { return bar }

            var slots = bar.chords
            let midpoint = target.startBeat + target.durationBeats / 2
            slots.insert(
                ChordSlot(chord: chord, startBeat: midpoint, durationBeats: target.durationBeats / 2),
                at: address.slot + 1
            )
            return Bar(chords: slots)
        }
    }

    /// Removes a chord, giving its time to the neighbour before it.
    ///
    /// A bar with no chords has no meaning, so the last one is never removed.
    public func removingChord(at address: ChordAddress) -> Song {
        updatingBar(section: address.section, bar: address.bar) { bar in
            guard bar.chords.count > 1, bar.chords.indices.contains(address.slot) else {
                return bar
            }
            var slots = bar.chords
            slots.remove(at: address.slot)
            // The first slot must always open the bar, or the bar starts silent.
            if address.slot == 0, !slots.isEmpty {
                slots[0] = ChordSlot(
                    chord: slots[0].chord,
                    startBeat: 0,
                    durationBeats: slots[0].durationBeats
                )
            }
            return Bar(chords: slots)
        }
    }

    /// Drags a chord to a new position within its bar.
    public func movingChord(at address: ChordAddress, toStartBeat beat: Double) -> Song {
        updatingBar(section: address.section, bar: address.bar) { bar in
            guard bar.chords.indices.contains(address.slot) else { return bar }
            var slots = bar.chords
            let target = slots[address.slot]
            // The bar has to start on something, so the opening chord stays put.
            let clamped = address.slot == 0
                ? 0
                : min(max(0, beat), beatsPerBar - 0.25)
            slots[address.slot] = ChordSlot(
                chord: target.chord,
                startBeat: clamped,
                durationBeats: target.durationBeats
            )
            return Bar(chords: slots)
        }
    }

    /// Sets the strumming pattern for every section.
    ///
    /// A recognised chart arrives without one — nothing in the audio says how
    /// it was strummed — so the player has to be able to choose. Applied to
    /// the whole song rather than a section at a time, because that is how a
    /// player thinks about it until they want otherwise.
    public func settingStrummingPattern(_ id: String?) -> Song {
        replacingSections(
            sections.map { section in
                Section(
                    name: section.name,
                    kind: section.kind,
                    bars: section.bars,
                    strummingPatternID: id,
                    lyrics: section.lyrics
                )
            }
        )
    }

    /// Every chord's address, in reading order: section by section, bar by
    /// bar, slot by slot.
    ///
    /// The compiler emits chord changes in this same order, so zipping the two
    /// gives the editor a way back from something on screen to the chord in the
    /// chart that produced it — without the timeline having to carry editing
    /// concerns it otherwise knows nothing about.
    public var chordAddresses: [ChordAddress] {
        var result: [ChordAddress] = []
        for (sectionIndex, section) in sections.enumerated() {
            for (barIndex, bar) in section.bars.enumerated() {
                for slotIndex in bar.chords.indices {
                    result.append(
                        ChordAddress(section: sectionIndex, bar: barIndex, slot: slotIndex)
                    )
                }
            }
        }
        return result
    }

    /// Every distinct chord in the chart, in first-appearance order. Drives the
    /// editor's "change all" picker.
    public var distinctChords: [Chord] {
        var seen: Set<Chord> = []
        var result: [Chord] = []
        for section in sections {
            for bar in section.bars {
                for slot in bar.chords where !seen.contains(slot.chord) {
                    seen.insert(slot.chord)
                    result.append(slot.chord)
                }
            }
        }
        return result
    }
}
