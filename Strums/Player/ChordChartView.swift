import ChordKit
import SongKit
import SwiftUI

/// A bar of the chart, with the chords in it and when it plays.
struct ChartBar: Identifiable, Hashable {
    let id: Int
    let sectionName: String
    /// True for the first bar of a section, which is where the label prints.
    let opensSection: Bool
    let chords: [Chord]
    let startTime: TimeInterval
    let endTime: TimeInterval
}

/// The chart laid out as bars.
///
/// A recognised chart has no lyrics — nothing in the audio says what anyone is
/// singing — so a lyric sheet has nothing to hang chords on. This is what a
/// chord chart looks like without words: bars in rows, read left to right, the
/// bar being played lit.
struct ChordChart {
    let bars: [ChartBar]

    var isEmpty: Bool { bars.isEmpty }

    func activeIndex(at time: TimeInterval) -> Int? {
        bars.lastIndex { $0.startTime <= time }
    }

    static func build(song: Song, timeline: Timeline, sections: SectionMap) -> ChordChart {
        let beatsPerBar = song.beatsPerBar
        var bars: [ChartBar] = []
        var index = 0

        for span in sections.spans {
            for (barIndex, bar) in span.section.bars.enumerated() {
                let start = span.startTime + Double(barIndex) * beatsPerBar * timeline.secondsPerBeat
                bars.append(
                    ChartBar(
                        id: index,
                        sectionName: span.section.name,
                        opensSection: barIndex == 0,
                        chords: bar.chords.map(\.chord),
                        startTime: start,
                        endTime: start + beatsPerBar * timeline.secondsPerBeat
                    )
                )
                index += 1
            }
        }
        return ChordChart(bars: bars)
    }
}

struct ChordChartView: View {
    let chart: ChordChart
    let currentTime: TimeInterval
    /// Set while editing, so a bar can be tapped to change its chord.
    var onEditBar: ((Int) -> Void)?

    private var activeIndex: Int? { chart.activeIndex(at: currentTime) }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(groupedRows, id: \.name) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.name.uppercased())
                                .font(Theme.label(11, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(Theme.inkTertiary)

                            LazyVGrid(columns: columns, spacing: 8) {
                                ForEach(group.bars) { bar in
                                    barCell(bar)
                                        .id(bar.id)
                                }
                            }
                        }
                    }
                    Color.clear.frame(height: 130)
                }
                .padding(.horizontal, Theme.Metrics.pagePadding)
                .padding(.top, 14)
            }
            .onChange(of: activeIndex) { _, newValue in
                guard let newValue else { return }
                withAnimation(.easeOut(duration: 0.35)) {
                    proxy.scrollTo(newValue, anchor: UnitPoint(x: 0.5, y: 0.35))
                }
            }
        }
    }

    private struct Group: Hashable {
        let name: String
        let bars: [ChartBar]
    }

    /// Bars gathered under the section they belong to.
    private var groupedRows: [Group] {
        var result: [Group] = []
        var current: [ChartBar] = []
        var name = ""

        for bar in chart.bars {
            if bar.opensSection, !current.isEmpty {
                result.append(Group(name: name, bars: current))
                current = []
            }
            if bar.opensSection { name = bar.sectionName }
            current.append(bar)
        }
        if !current.isEmpty { result.append(Group(name: name, bars: current)) }
        return result
    }

    private func barCell(_ bar: ChartBar) -> some View {
        let isActive = bar.id == activeIndex
        let isPast = activeIndex.map { bar.id < $0 } ?? false

        return Button {
            onEditBar?(bar.id)
        } label: {
            VStack(spacing: 2) {
                ForEach(Array(bar.chords.enumerated()), id: \.offset) { _, chord in
                    Text(chord.name())
                        .font(Theme.chord(bar.chords.count > 1 ? 15 : 19))
                        .foregroundStyle(isActive ? Theme.card : (isPast ? Theme.inkFaint : Theme.ink))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isActive ? Theme.accent : Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        onEditBar != nil ? Theme.accent.opacity(0.5) : Theme.hairline,
                        style: StrokeStyle(
                            lineWidth: 1,
                            dash: onEditBar != nil ? [3, 2] : []
                        )
                    )
            )
            .animation(.easeOut(duration: 0.18), value: isActive)
        }
        .buttonStyle(.plain)
        .disabled(onEditBar == nil)
    }
}
