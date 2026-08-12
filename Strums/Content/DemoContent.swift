import ChordKit
import Foundation
import SongKit

/// Bundled demo chart.
///
/// The lyrics here are written for this project. Charts for real songs carry
/// lyrics only where they come from a licensed provider — the compiler's
/// `includeLyrics` switch is what keeps a generated chart chords-only until
/// that is in place.
enum DemoContent {

    static func chord(_ symbol: String) -> Chord {
        guard let chord = Chord(symbol: symbol) else {
            preconditionFailure("unparseable demo chord: \(symbol)")
        }
        return chord
    }

    /// Convenience for writing a line as words on beats.
    private static func line(
        _ pairs: [(String, Double)],
        endingAt endBeat: Double,
        endWord: String
    ) -> [LyricWord] {
        pairs.map { LyricWord(text: $0.0, beat: $0.1) }
            + [LyricWord(text: endWord, beat: endBeat, endsLine: true)]
    }

    static let song = Song(
        id: "kitchen-light",
        title: "Kitchen Light",
        artist: "Strums",
        tempo: 96,
        capo: 0,
        sections: [
            Section(
                name: "Verse 1",
                kind: .verse,
                bars: [
                    .whole(chord("C"), beats: 4),
                    .whole(chord("G"), beats: 4),
                    .whole(chord("Am"), beats: 4),
                    .whole(chord("F"), beats: 4),
                ],
                strummingPatternID: "old-faithful",
                lyrics:
                    line(
                        [("Morning", 0), ("came", 1), ("in", 1.5), ("through", 2), ("the", 2.5)],
                        endingAt: 3, endWord: "door"
                    )
                    + line(
                        [("I", 4), ("left", 4.5), ("the", 5), ("kettle", 5.5)],
                        endingAt: 6.5, endWord: "on"
                    )
                    + line(
                        [("Every", 8), ("song", 9), ("I", 9.5), ("never", 10)],
                        endingAt: 11, endWord: "wrote"
                    )
                    + line(
                        [("Is", 12), ("humming", 12.5), ("in", 13.5), ("the", 14)],
                        endingAt: 14.5, endWord: "hall"
                    )
            ),
            Section(
                name: "Chorus",
                kind: .chorus,
                bars: [
                    .whole(chord("F"), beats: 4),
                    .whole(chord("C"), beats: 4),
                    .split(chord("G"), chord("Am"), beats: 4),
                    .whole(chord("F"), beats: 4),
                ],
                strummingPatternID: "folk",
                lyrics:
                    line(
                        [("So", 0), ("hold", 0.5), ("the", 1.5), ("line", 2), ("a", 3), ("little", 3.5)],
                        endingAt: 4.5, endWord: "longer"
                    )
                    + line(
                        [("hold", 6), ("it", 6.5), ("till", 7)],
                        endingAt: 8, endWord: "morning"
                    )
                    + line(
                        [("comes", 10), ("around", 11), ("and", 12), ("finds", 12.5), ("us", 13.5)],
                        endingAt: 14.5, endWord: "here"
                    )
            ),
            Section(
                name: "Verse 2",
                kind: .verse,
                bars: [
                    .whole(chord("C"), beats: 4),
                    .whole(chord("G"), beats: 4),
                    .whole(chord("Am"), beats: 4),
                    .split(chord("F"), chord("G"), beats: 4),
                ],
                strummingPatternID: "old-faithful",
                lyrics:
                    line(
                        [("Nothing", 0), ("here", 1), ("has", 1.5), ("moved", 2), ("since", 2.5)],
                        endingAt: 3, endWord: "then"
                    )
                    + line(
                        [("the", 4), ("chair", 4.5), ("beside", 5.5), ("the", 6.5)],
                        endingAt: 7, endWord: "wall"
                    )
                    + line(
                        [("I", 8), ("play", 8.5), ("it", 9.5), ("slow", 10)],
                        endingAt: 11, endWord: "again"
                    )
                    + line(
                        [("and", 12), ("let", 12.5), ("the", 13), ("evening", 13.5)],
                        endingAt: 15, endWord: "fall"
                    )
            ),
        ]
    )

    static let library: [Song] = [song]
}
