import ChordKit
import Foundation

public struct TimeSignature: Hashable, Sendable, Codable {
    public let beatsPerBar: Int
    /// Note value that gets the beat: 4 = quarter, 8 = eighth.
    public let beatUnit: Int

    public init(beatsPerBar: Int, beatUnit: Int = 4) {
        self.beatsPerBar = beatsPerBar
        self.beatUnit = beatUnit
    }

    public static let fourFour = TimeSignature(beatsPerBar: 4)
    public static let threeFour = TimeSignature(beatsPerBar: 3)
    public static let sixEight = TimeSignature(beatsPerBar: 6, beatUnit: 8)
}

/// A chord held for a span of beats within its bar.
public struct ChordSlot: Hashable, Sendable, Codable {
    /// The chord as it sounds. Fretted shapes are derived by transposing for capo.
    public let chord: Chord
    /// Beats from the start of the bar.
    public let startBeat: Double
    public let durationBeats: Double

    public init(chord: Chord, startBeat: Double = 0, durationBeats: Double) {
        self.chord = chord
        self.startBeat = startBeat
        self.durationBeats = durationBeats
    }
}

public struct Bar: Hashable, Sendable, Codable {
    public let chords: [ChordSlot]

    public init(chords: [ChordSlot]) {
        self.chords = chords
    }

    /// One chord filling the whole bar — by far the most common case in charts.
    public static func whole(_ chord: Chord, beats: Double) -> Bar {
        Bar(chords: [ChordSlot(chord: chord, startBeat: 0, durationBeats: beats)])
    }

    /// Two chords splitting the bar evenly.
    public static func split(_ first: Chord, _ second: Chord, beats: Double) -> Bar {
        Bar(chords: [
            ChordSlot(chord: first, startBeat: 0, durationBeats: beats / 2),
            ChordSlot(chord: second, startBeat: beats / 2, durationBeats: beats / 2),
        ])
    }
}

/// A word of lyric anchored to a beat offset within its section.
///
/// Word-level rather than line-level because the player highlights the word
/// currently being sung, and because chord changes land mid-word often enough
/// that line granularity puts them in the wrong place.
public struct LyricWord: Hashable, Sendable, Codable {
    public let text: String
    /// Beats from the start of the section.
    public let beat: Double
    /// True when this word ends a printed line.
    public let endsLine: Bool

    public init(text: String, beat: Double, endsLine: Bool = false) {
        self.text = text
        self.beat = beat
        self.endsLine = endsLine
    }
}

public enum SectionKind: String, Hashable, Sendable, Codable {
    case intro, verse, preChorus, chorus, bridge, solo, outro
}

public struct Section: Hashable, Sendable, Codable {
    public let name: String
    public let kind: SectionKind
    public let bars: [Bar]
    /// Identifier of the strumming pattern this section uses, if any.
    public let strummingPatternID: String?
    /// Lyrics for this section, beats measured from the section start.
    public let lyrics: [LyricWord]

    public init(
        name: String,
        kind: SectionKind,
        bars: [Bar],
        strummingPatternID: String? = nil,
        lyrics: [LyricWord] = []
    ) {
        self.name = name
        self.kind = kind
        self.bars = bars
        self.strummingPatternID = strummingPatternID
        self.lyrics = lyrics
    }
}

/// Where a song's chart came from, which determines how much to trust it.
public enum ChartProvenance: String, Hashable, Sendable, Codable {
    /// Written by hand and checked. Lyrics may be shown.
    case authored
    /// Produced by the chord recogniser. Editable, and shown with a confidence hint.
    case generated
    /// Generated, then corrected by the user.
    case corrected
}

public struct Song: Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let title: String
    public let artist: String
    /// Quarter-note beats per minute at full speed.
    public let tempo: Double
    public let timeSignature: TimeSignature
    /// Capo position the chart assumes. Shapes are the sounding chords
    /// transposed down by this many frets.
    public let capo: Int
    public let sections: [Section]
    public let provenance: ChartProvenance

    public init(
        id: String,
        title: String,
        artist: String,
        tempo: Double,
        timeSignature: TimeSignature = .fourFour,
        capo: Int = 0,
        sections: [Section],
        provenance: ChartProvenance = .authored
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.tempo = tempo
        self.timeSignature = timeSignature
        self.capo = capo
        self.sections = sections
        self.provenance = provenance
    }

    /// Total length in beats, summing every bar of every section.
    public var totalBeats: Double {
        Double(sections.reduce(0) { $0 + $1.bars.count }) * Double(timeSignature.beatsPerBar)
    }
}
