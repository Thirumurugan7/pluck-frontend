import ChordKit
import Foundation
import SongKit

/// A word of lyric as the sheet needs it: text, when it is sung, and the chord
/// change that lands on it, if any.
struct SheetWord: Identifiable, Hashable {
    let id: Int
    let text: String
    let time: TimeInterval
    /// Shown as a badge above this word.
    let chord: Chord?
    /// Where that chord lives in the chart, so tapping the badge can edit it.
    let address: ChordAddress?
}

/// One printed line.
struct SheetLine: Identifiable, Hashable {
    let id: Int
    let words: [SheetWord]

    var startTime: TimeInterval { words.first?.time ?? 0 }
    var endTime: TimeInterval { words.last?.time ?? 0 }
}

/// A chart laid out for reading: lines of words with chord badges over the word
/// the change falls on.
///
/// Built once per compiled timeline rather than per frame — the layout is fixed
/// as soon as tempo and capo are known, and only the highlight moves.
struct LyricSheet {
    let lines: [SheetLine]

    var isEmpty: Bool { lines.isEmpty }

    /// Index of the line being sung at `time`, or the next one due.
    func activeLineIndex(at time: TimeInterval) -> Int? {
        guard !lines.isEmpty else { return nil }
        // Last line whose first word has already been reached.
        var candidate: Int?
        for (index, line) in lines.enumerated() {
            if line.startTime <= time { candidate = index } else { break }
        }
        return candidate ?? 0
    }

    /// Builds the sheet from a compiled timeline.
    ///
    /// Chord badges are attached to the first word at or after the change, so a
    /// chord that falls mid-phrase sits over the syllable it actually changes
    /// on rather than at the start of the line.
    static func build(from timeline: Timeline, song: Song) -> LyricSheet {
        var pendingWords: [(text: String, time: TimeInterval, endsLine: Bool)] = []
        for timed in timeline.events {
            guard case let .lyric(text, endsLine) = timed.event else { continue }
            pendingWords.append((text, timed.time, endsLine))
        }
        guard !pendingWords.isEmpty else { return LyricSheet(lines: []) }

        // Chord changes come out of the compiler in the same order the chart
        // holds them, so pairing them with the chart's addresses gives each
        // badge a way back to the chord it came from.
        let addresses = song.chordAddresses
        let changes = timeline.chordChanges

        var chordForWordIndex: [Int: Chord] = [:]
        var addressForWordIndex: [Int: ChordAddress] = [:]
        for (offset, change) in changes.enumerated() {
            // A change slightly ahead of a word still belongs to that word;
            // without the tolerance, rounding puts badges one word late.
            let tolerance = 0.02
            if let wordIndex = pendingWords.firstIndex(where: { $0.time >= change.time - tolerance }) {
                // First change wins, so a repeated chord does not overwrite a
                // more specific one already attached.
                if chordForWordIndex[wordIndex] == nil {
                    chordForWordIndex[wordIndex] = change.shape
                    if offset < addresses.count {
                        addressForWordIndex[wordIndex] = addresses[offset]
                    }
                }
            }
        }

        var lines: [SheetLine] = []
        var currentWords: [SheetWord] = []
        var lineIndex = 0

        for (index, word) in pendingWords.enumerated() {
            currentWords.append(
                SheetWord(
                    id: index,
                    text: word.text,
                    time: word.time,
                    chord: chordForWordIndex[index],
                    address: addressForWordIndex[index]
                )
            )
            if word.endsLine {
                lines.append(SheetLine(id: lineIndex, words: currentWords))
                lineIndex += 1
                currentWords = []
            }
        }
        if !currentWords.isEmpty {
            lines.append(SheetLine(id: lineIndex, words: currentWords))
        }

        return LyricSheet(lines: lines)
    }
}
