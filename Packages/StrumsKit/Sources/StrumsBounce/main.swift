import AudioEngineKit
import ChordKit
import Foundation
import SongKit

/// Renders a demo chart to a WAV so the synthesis can be listened to without
/// building the app. Useful for judging tone changes by ear during development.
///
///     swift run StrumsBounce [output.wav] [pattern-id] [tempo]

func chord(_ symbol: String) -> Chord {
    guard let chord = Chord(symbol: symbol) else {
        fatalError("unparseable chord: \(symbol)")
    }
    return chord
}

let arguments = CommandLine.arguments
let outputPath = arguments.count > 1 ? arguments[1] : "strums-demo.wav"
let patternID = arguments.count > 2 ? arguments[2] : "old-faithful"
let tempo = arguments.count > 3 ? Double(arguments[3]) ?? 96 : 96

// I-V-vi-IV twice, then a turnaround with a couple of split bars.
let progression: [Bar] = [
    .whole(chord("C"), beats: 4),
    .whole(chord("G"), beats: 4),
    .whole(chord("Am"), beats: 4),
    .whole(chord("F"), beats: 4),
    .whole(chord("C"), beats: 4),
    .whole(chord("G"), beats: 4),
    .split(chord("Am"), chord("F"), beats: 4),
    .split(chord("G"), chord("C"), beats: 4),
]

let song = Song(
    id: "demo",
    title: "Demo Progression",
    artist: "StrumsBounce",
    tempo: tempo,
    sections: [
        Section(name: "Demo", kind: .verse, bars: progression, strummingPatternID: patternID)
    ]
)

let timeline = TimelineCompiler.compile(song, options: .init(countInBars: 1))
let audio = TimelineRenderer.render(
    timeline,
    options: .init(clickMode: .countIn, tailSeconds: 3.0)
)

let url = URL(fileURLWithPath: outputPath)
try WAVWriter.write(audio, sampleRate: 44_100, to: url)

let seconds = Double(audio.count) / 44_100
print("Wrote \(url.path)")
print(String(format: "  %.1f s, %d strums, pattern '%@' at %.0f BPM",
             seconds,
             timeline.events.filter { if case .strum = $0.event { true } else { false } }.count,
             patternID,
             tempo))
