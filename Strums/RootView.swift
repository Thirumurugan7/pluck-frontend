import ChordKit
import SongKit
import SwiftUI

/// Temporary shell. Proves the engine packages link and render inside the app,
/// and gives the player somewhere to grow from.
struct RootView: View {
    private let timeline = TimelineCompiler.compile(
        DemoContent.song,
        options: .init(countInBars: 1)
    )

    var body: some View {
        NavigationStack {
            List {
                Section("Chart") {
                    ForEach(Array(timeline.chordChanges.enumerated()), id: \.offset) { _, change in
                        HStack {
                            Text(change.sounding.name())
                                .font(.headline.monospaced())
                            Spacer()
                            Text(String(format: "%.2fs", change.time))
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Compiled") {
                    LabeledContent("Events", value: "\(timeline.events.count)")
                    LabeledContent("Duration", value: String(format: "%.1fs", timeline.duration))
                    LabeledContent(
                        "Beat",
                        value: String(format: "%.0f ms", timeline.secondsPerBeat * 1000)
                    )
                }
            }
            .navigationTitle(DemoContent.song.title)
        }
    }
}

enum DemoContent {
    static func chord(_ symbol: String) -> Chord {
        guard let chord = Chord(symbol: symbol) else {
            preconditionFailure("unparseable demo chord: \(symbol)")
        }
        return chord
    }

    static let song = Song(
        id: "demo",
        title: "Demo Progression",
        artist: "Strums",
        tempo: 96,
        sections: [
            Section(
                name: "Verse",
                kind: .verse,
                bars: [
                    .whole(chord("C"), beats: 4),
                    .whole(chord("G"), beats: 4),
                    .whole(chord("Am"), beats: 4),
                    .whole(chord("F"), beats: 4),
                ],
                strummingPatternID: "old-faithful"
            )
        ]
    )
}

#Preview {
    RootView()
}
