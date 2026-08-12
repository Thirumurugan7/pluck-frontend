import ChordKit
import SongKit
import SwiftUI

/// The scrolling chord sheet: lyrics with chord badges above the words the
/// changes land on.
///
/// This is the screen's main content, not a decoration around the chords. A
/// player reads ahead along the words and uses the badges to know what is
/// coming, so the words carry the layout and the chords attach to them.
struct LyricSheetView: View {
    let sheet: LyricSheet
    let currentTime: TimeInterval
    /// Set while editing. Badges become tappable and gain a handle.
    var onEditChord: ((ChordAddress) -> Void)?

    private var isEditing: Bool { onEditChord != nil }

    private var activeIndex: Int? {
        sheet.activeLineIndex(at: currentTime)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 26) {
                    // Space so the first line can sit at the reading position
                    // rather than jammed against the top edge.
                    Color.clear.frame(height: 40)

                    ForEach(sheet.lines) { line in
                        lineView(line)
                            .id(line.id)
                    }

                    Color.clear.frame(height: 260)
                }
                .padding(.horizontal, Theme.Metrics.pagePadding)
            }
            .onChange(of: activeIndex) { _, newValue in
                guard let newValue else { return }
                withAnimation(.easeOut(duration: 0.45)) {
                    // Anchored above centre: a player needs to see what is
                    // coming more than what has gone.
                    proxy.scrollTo(newValue, anchor: UnitPoint(x: 0, y: 0.34))
                }
            }
        }
    }

    @ViewBuilder
    private func lineView(_ line: SheetLine) -> some View {
        let state = state(for: line)

        FlowLayout(horizontalSpacing: 7, verticalSpacing: 14) {
            ForEach(line.words) { word in
                wordView(word, state: state)
            }
        }
        .opacity(state == .upcoming ? 0.75 : 1)
    }

    private func wordView(_ word: SheetWord, state: LineState) -> some View {
        Text(word.text)
            .font(Theme.lyric(state == .active ? 26 : 22))
            .foregroundStyle(colour(for: state))
            // Reserves the badge's height so every word sits on one baseline.
            .padding(.top, 24)
            // An overlay, not a stack: a badge wider than its word must not
            // stretch the word's column, or "I" under a "Bbmaj7" opens a hole
            // in the middle of the line.
            .overlay(alignment: .topLeading) {
                if let chord = word.chord {
                    badge(chord, for: word, state: state)
                }
            }
            .animation(.easeOut(duration: 0.25), value: state)
    }

    @ViewBuilder
    private func badge(_ chord: Chord, for word: SheetWord, state: LineState) -> some View {
        let label = Text(chord.name())
            .font(Theme.chord(13))
            .foregroundStyle(
                isEditing
                    ? Theme.accent
                    : (state == .active ? Theme.accent : Theme.inkTertiary)
            )
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(
                    state == .active || isEditing
                        ? Theme.accentSoft
                        : Theme.hairline.opacity(0.45)
                )
            )
            // A dashed outline while editing, so it reads as something you can
            // act on rather than a label that happens to be tinted.
            .overlay(
                Capsule().strokeBorder(
                    isEditing ? Theme.accent.opacity(0.55) : .clear,
                    style: StrokeStyle(lineWidth: 1, dash: [3, 2])
                )
            )
            .fixedSize()

        if let onEditChord, let address = word.address {
            Button { onEditChord(address) } label: { label }
                .buttonStyle(.plain)
        } else {
            label
        }
    }

    private enum LineState {
        case past, active, upcoming
    }

    private func state(for line: SheetLine) -> LineState {
        guard let activeIndex else { return .upcoming }
        if line.id == activeIndex { return .active }
        return line.id < activeIndex ? .past : .upcoming
    }

    private func colour(for state: LineState) -> Color {
        switch state {
        case .active: Theme.ink
        case .past: Theme.inkFaint
        case .upcoming: Theme.inkSecondary
        }
    }
}
