import ChordKit
import SongKit
import SwiftUI

/// The chord diagrams running across the top of the song screen.
///
/// The chord being played sits raised and full size; its neighbours shrink and
/// fade either side. Showing the sequence rather than a single diagram is what
/// lets a player prepare the next shape — the row is a short window onto the
/// chart, not a status readout.
struct ChordFilmstripView: View {
    let changes: [(time: TimeInterval, sounding: Chord, shape: Chord)]
    let currentTime: TimeInterval

    /// Consecutive repeats of the same shape collapsed into one entry.
    ///
    /// A chart that holds a chord across a section boundary emits two changes
    /// for it, and showing the same diagram twice in a row reads as a mistake
    /// rather than as information.
    private var entries: [(time: TimeInterval, shape: Chord)] {
        var result: [(TimeInterval, Chord)] = []
        for change in changes {
            if result.last?.1 == change.shape { continue }
            result.append((change.time, change.shape))
        }
        return result
    }

    private func activeIndex(in entries: [(time: TimeInterval, shape: Chord)]) -> Int {
        var candidate = 0
        for (index, entry) in entries.enumerated() {
            if entry.time <= currentTime { candidate = index } else { break }
        }
        return candidate
    }

    var body: some View {
        let entries = entries
        let active = activeIndex(in: entries)

        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .center, spacing: 14) {
                    // Leading inset so the first chord can reach the centre.
                    Color.clear.frame(width: 90)

                    ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                        diagram(for: entry.shape, isActive: index == active)
                            .id(index)
                    }

                    Color.clear.frame(width: 140)
                }
                .padding(.vertical, 12)
            }
            .onChange(of: active) { _, newValue in
                withAnimation(.easeOut(duration: 0.4)) {
                    proxy.scrollTo(newValue, anchor: UnitPoint(x: 0.32, y: 0.5))
                }
            }
        }
        .background(Theme.wheat.opacity(0.55))
    }

    private func diagram(for chord: Chord, isActive: Bool) -> some View {
        ChordDiagramView(
            chord: chord,
            voicing: ChordLibrary.preferredVoicing(for: chord),
            showsName: true
        )
        .frame(width: isActive ? 96 : 62)
        .padding(isActive ? 12 : 6)
        .background {
            if isActive {
                RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous)
                    .fill(Theme.card)
                    .shadow(color: Theme.ink.opacity(0.12), radius: 10, x: 0, y: 4)
            }
        }
        .opacity(isActive ? 1 : 0.42)
        .animation(.easeOut(duration: 0.3), value: isActive)
    }
}
