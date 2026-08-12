import ChordKit
import SongKit
import SwiftUI

/// The song screen: a chord sheet you read while it plays.
///
/// Chord diagrams run across the top, the lyric sheet scrolls beneath with
/// chord badges over the words, and the transport floats over the content
/// rather than sitting in a bar that steals height from the sheet.
struct PlayerView: View {
    let song: Song
    var autoPlay = false

    @State private var engine = PlaybackEngine()
    @State private var sheet = LyricSheet(lines: [])
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Theme.paper.ignoresSafeArea()

            VStack(spacing: 0) {
                header

                if let timeline = engine.timeline {
                    TimelineView(.animation(paused: !engine.isPlaying)) { _ in
                        let now = engine.currentTime

                        VStack(spacing: 0) {
                            ChordFilmstripView(
                                changes: timeline.chordChanges,
                                currentTime: now
                            )
                            .frame(height: 150)

                            Divider().overlay(Theme.hairline)

                            if sheet.isEmpty {
                                emptySheetNotice
                            } else {
                                LyricSheetView(sheet: sheet, currentTime: now)
                            }
                        }
                    }
                } else {
                    Spacer()
                    ProgressView().tint(Theme.inkTertiary)
                    Spacer()
                }
            }

            transport
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            engine.load(song: song)
            rebuildSheet()
            if autoPlay { engine.play() }
        }
        .onChange(of: engine.timeline) { _, _ in rebuildSheet() }
        .onDisappear { engine.stop() }
    }

    private func rebuildSheet() {
        guard let timeline = engine.timeline else { return }
        sheet = LyricSheet.build(from: timeline)
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "arrow.left")
                    .font(Theme.label(17, weight: .semibold))
                    .foregroundStyle(Theme.ink)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(song.title)
                    .font(Theme.display(20))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(song.artist)
                    .font(Theme.label(13, weight: .regular))
                    .foregroundStyle(Theme.inkTertiary)
            }

            Spacer()

            transposeControl
            capoPill
        }
        .padding(.horizontal, Theme.Metrics.pagePadding)
        .padding(.bottom, 12)
    }

    private var transposeControl: some View {
        Menu {
            ForEach((-5...5).reversed(), id: \.self) { steps in
                Button {
                    engine.capo = max(0, -steps)
                } label: {
                    Text(steps == 0 ? "Original key" : (steps > 0 ? "+\(steps)" : "\(steps)"))
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(Theme.label(15, weight: .semibold))
                .foregroundStyle(Theme.inkSecondary)
                .padding(8)
        }
    }

    private var capoPill: some View {
        Menu {
            ForEach(0...7, id: \.self) { fret in
                Button {
                    engine.capo = fret
                } label: {
                    Text(fret == 0 ? "No capo" : "Capo \(fret)")
                }
            }
        } label: {
            Text(engine.capo == 0 ? "No capo" : "Capo \(engine.capo)")
                .font(Theme.label(13, weight: .semibold))
                .foregroundStyle(Theme.inkSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .strokeBorder(Theme.hairline, lineWidth: 1)
                        .background(Capsule().fill(Theme.card))
                )
        }
    }

    private var emptySheetNotice: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "text.alignleft")
                .font(.system(size: 26))
                .foregroundStyle(Theme.inkFaint)
            Text("Chords only")
                .font(Theme.label(15, weight: .semibold))
                .foregroundStyle(Theme.inkSecondary)
            Text("This chart has no lyrics attached.")
                .font(Theme.label(13, weight: .regular))
                .foregroundStyle(Theme.inkTertiary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Transport

    /// Floats over the sheet, so the words keep the full height of the screen.
    private var transport: some View {
        HStack(spacing: 16) {
            Button { engine.restart() } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(Theme.label(15, weight: .semibold))
                    .foregroundStyle(Theme.inkSecondary)
            }

            Button { engine.togglePlayback() } label: {
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(Theme.card)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(Theme.accent))
            }

            Menu {
                ForEach([0.5, 0.6, 0.7, 0.8, 0.9, 1.0], id: \.self) { scale in
                    Button("\(Int(scale * 100))%") { engine.tempoScale = scale }
                }
            } label: {
                Text("\(Int(engine.tempoScale * 100))%")
                    .font(Theme.label(14, weight: .semibold))
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(minWidth: 44)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(
            Capsule()
                .fill(Theme.card)
                .shadow(color: Theme.ink.opacity(0.16), radius: 14, x: 0, y: 5)
        )
        // Tucked into the corner rather than centred: floating controls sit on
        // top of the sheet, and the middle of the line is the worst place to
        // cover.
        .padding(.trailing, Theme.Metrics.pagePadding)
        .padding(.bottom, 24)
    }
}

#Preview {
    NavigationStack {
        PlayerView(song: DemoContent.song)
    }
}
