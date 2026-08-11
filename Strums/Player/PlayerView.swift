import ChordKit
import SongKit
import SwiftUI

/// The song screen: chords fall toward the hit line while the chart plays.
struct PlayerView: View {
    let song: Song
    /// Starts playing as soon as the screen appears, for entry points that
    /// mean "carry on where I left off".
    var autoPlay = false

    @State private var engine = PlaybackEngine()

    var body: some View {
        VStack(spacing: 0) {
            if let timeline = engine.timeline {
                // Redraws every frame while playing, reading the playhead
                // straight from the audio engine. Paused, it settles and stops
                // costing anything.
                TimelineView(.animation(paused: !engine.isPlaying)) { _ in
                    let now = engine.currentTime

                    VStack(spacing: 0) {
                        FallingChordsView(timeline: timeline, currentTime: now)
                            .frame(maxHeight: .infinity)

                        chordStrip(timeline: timeline, now: now)
                    }
                }
            } else {
                ProgressView().frame(maxHeight: .infinity)
            }

            controls
        }
        .background(Color(.systemBackground))
        .navigationTitle(song.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            engine.load(song: song)
            if autoPlay { engine.play() }
        }
        .onDisappear { engine.stop() }
    }

    /// Current chord large, next one small beside it — what a player needs to
    /// see without looking away from the falling lane.
    private func chordStrip(timeline: Timeline, now: TimeInterval) -> some View {
        let changes = timeline.chordChanges
        let current = changes.last { $0.time <= now }
        let next = changes.first { $0.time > now }

        return HStack(alignment: .top, spacing: 28) {
            diagram(for: current?.shape, label: "Now", width: 104)
            diagram(for: next?.shape, label: "Next", width: 74)
                .opacity(0.55)
            Spacer()
            if let next {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("in")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Text(String(format: "%.1fs", max(0, next.time - now)))
                        .font(.system(.title3, design: .rounded, weight: .medium))
                        .monospacedDigit()
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(height: 190, alignment: .top)
        .background(Color(.secondarySystemBackground))
    }

    private func diagram(for chord: Chord?, label: String, width: CGFloat) -> some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.tertiary)
            if let chord {
                ChordDiagramView(chord: chord, voicing: ChordLibrary.preferredVoicing(for: chord))
                    .frame(width: width)
            } else {
                Color.clear.frame(width: width, height: 1)
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 14) {
            HStack(spacing: 30) {
                Button {
                    engine.restart()
                } label: {
                    Image(systemName: "backward.end.fill").font(.title3)
                }

                Button {
                    engine.togglePlayback()
                } label: {
                    Image(systemName: engine.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 54))
                }

                Menu {
                    ForEach([0, 1, 2, 3, 4, 5], id: \.self) { fret in
                        Button {
                            engine.capo = fret
                        } label: {
                            Text(fret == 0 ? "No capo" : "Capo \(fret)")
                        }
                    }
                } label: {
                    VStack(spacing: 1) {
                        Image(systemName: "guitars.fill").font(.title3)
                        Text(engine.capo == 0 ? "No capo" : "Capo \(engine.capo)")
                            .font(.caption2)
                    }
                }
            }

            HStack(spacing: 12) {
                Image(systemName: "tortoise.fill")
                    .foregroundStyle(.tertiary)
                Slider(value: $engine.tempoScale, in: 0.5...1.0, step: 0.05)
                Image(systemName: "hare.fill")
                    .foregroundStyle(.tertiary)
                Text("\(Int(engine.tempoScale * 100))%")
                    .font(.caption.monospacedDigit())
                    .frame(width: 42, alignment: .trailing)
            }
            .padding(.horizontal, 24)
        }
        .padding(.vertical, 18)
        .background(.bar)
    }
}

#Preview {
    NavigationStack {
        PlayerView(song: DemoContent.song)
    }
}
