import ChordKit
import SongKit
import SwiftUI
import UniformTypeIdentifiers

/// The song screen: a chord sheet you read while it plays.
///
/// Chord diagrams run across the top, the lyric sheet scrolls beneath with
/// chord badges over the words, and the transport floats over the content
/// rather than sitting in a bar that steals height from the sheet.
struct PlayerView: View {
    let song: Song
    var autoPlay = false
    /// The recording this chart came from, for imported songs. Nil plays the
    /// synthesised backing instead.
    var audioURL: URL?
    /// Where the chart's first beat sits inside that recording.
    var initialAlignment: TimeInterval = 0

    @State private var engine = PlaybackEngine()
    @State private var sheet = LyricSheet(lines: [])
    @State private var sections = SectionMap(spans: [])
    @State private var chordChart = ChordChart(bars: [])
    @State private var isChoosingAudio = false
    /// The chart as edited. The song passed in stays untouched, so reverting
    /// costs nothing and never has to reload from storage.
    @State private var chart: Song?
    @State private var isEditing = false
    @State private var editingAddress: ChordAddress?
    @Environment(\.dismiss) private var dismiss

    private var workingChart: Song { chart ?? song }
    private var hasEdits: Bool { chart != nil && chart != song }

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

                            patternStrip(timeline: timeline, now: now)

                            Divider().overlay(Theme.hairline)

                            if sheet.isEmpty {
                                // No lyrics — a recognised chart never has any.
                                // Bars in a grid is what a chord chart looks
                                // like without words, and it beats a notice
                                // explaining what is absent.
                                ChordChartView(
                                    chart: chordChart,
                                    currentTime: now,
                                    onEditBar: isEditing ? { editBar($0) } : nil
                                )
                            } else {
                                LyricSheetView(
                                    sheet: sheet,
                                    currentTime: now,
                                    onEditChord: isEditing ? { editingAddress = $0 } : nil
                                )
                            }
                        }
                    }
                } else {
                    Spacer()
                    ProgressView().tint(Theme.inkTertiary)
                    Spacer()
                }
            }

            VStack(alignment: .trailing, spacing: 10) {
                if engine.source.isFile {
                    alignmentBar
                }
                transport
            }
        }
        .fileImporter(
            isPresented: $isChoosingAudio,
            allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav, .aiff],
            allowsMultipleSelection: false
        ) { result in
            handleImport(result)
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $editingAddress) { address in
            if let chord = workingChart.chord(at: address) {
                ChordEditSheet(
                    current: chord,
                    inChart: workingChart.distinctChords,
                    onChange: { replacement, scope in
                        apply {
                            scope == .everywhere
                                ? $0.replacingAllOccurrences(of: chord, with: replacement)
                                : $0.replacingChord(at: address, with: replacement)
                        }
                    },
                    onDelete: { apply { $0.removingChord(at: address) } },
                    onInsert: { chosen in apply { $0.insertingChord(chosen, after: address) } }
                )
            }
        }
        .onAppear {
            if chart == nil { chart = song }
            engine.load(song: workingChart)
            if let audioURL {
                engine.useFile(
                    url: audioURL,
                    name: song.title,
                    alignment: initialAlignment
                )
            }
            rebuildSheet()
            if autoPlay { engine.play() }
        }
        .onChange(of: engine.timeline) { _, _ in rebuildSheet() }
        .onDisappear { engine.stop() }
    }

    private func rebuildSheet() {
        guard let timeline = engine.timeline else { return }
        sheet = LyricSheet.build(from: timeline, song: workingChart)
        sections = SectionMap.build(song: workingChart, timeline: timeline)
        chordChart = ChordChart.build(
            song: workingChart,
            timeline: timeline,
            sections: sections
        )
    }

    /// Opens the editor on the first chord of a bar in the grid.
    private func editBar(_ barIndex: Int) {
        var seen = 0
        for (sectionIndex, section) in workingChart.sections.enumerated() {
            for barOffset in section.bars.indices {
                if seen == barIndex {
                    editingAddress = ChordAddress(
                        section: sectionIndex,
                        bar: barOffset,
                        slot: 0
                    )
                    return
                }
                seen += 1
            }
        }
    }

    /// Applies an edit and reloads, so what is heard always matches what is
    /// shown. Playback stops first: re-rendering underneath a running playhead
    /// would leave the audio a bar behind the sheet.
    private func apply(_ edit: (Song) -> Song) {
        engine.pause()
        chart = edit(workingChart)
        engine.load(song: workingChart)
        rebuildSheet()
    }

    private func revertEdits() {
        engine.pause()
        chart = song
        engine.load(song: song)
        rebuildSheet()
    }

    /// The pattern in force, with the beat position that drives its highlight.
    @ViewBuilder
    private func patternStrip(timeline: Timeline, now: TimeInterval) -> some View {
        let span = sections.span(at: now)
        let pattern = span?.section.strummingPatternID.flatMap(StrummingPattern.builtIn(id:))
        let beatsIn = span.map { (now - $0.startTime) / timeline.secondsPerBeat } ?? 0

        StrummingPatternView(
            pattern: pattern,
            sectionName: span?.section.name ?? song.title,
            beatsIntoSection: beatsIn,
            isPlaying: engine.isPlaying,
            onChoosePattern: { id in
                apply { $0.settingStrummingPattern(id) }
            }
        )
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

            editToggle
            sourceControl
            transposeControl
            capoPill
        }
        .padding(.horizontal, Theme.Metrics.pagePadding)
        .padding(.bottom, 12)
    }

    /// Turns the sheet into something you can correct.
    private var editToggle: some View {
        HStack(spacing: 2) {
            // Revert appears only once there is something to revert, so the
            // control is never a dead button.
            if isEditing, hasEdits {
                Button { revertEdits() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(Theme.label(15, weight: .semibold))
                        .foregroundStyle(Theme.inkSecondary)
                        .padding(8)
                }
            }

            Button {
                isEditing.toggle()
                if isEditing { engine.pause() }
            } label: {
                Image(systemName: isEditing ? "checkmark.circle.fill" : "pencil")
                    .font(Theme.label(16, weight: .semibold))
                    .foregroundStyle(isEditing ? Theme.accent : Theme.inkSecondary)
                    .padding(8)
            }
        }
    }

    /// Chooses what sounds under the chart.
    private var sourceControl: some View {
        Menu {
            Button {
                engine.useSynthesisedBacking()
            } label: {
                Label("Backing track", systemImage: "guitars")
            }
            Button {
                isChoosingAudio = true
            } label: {
                Label("Play along with a file…", systemImage: "waveform")
            }
            if engine.source.isFile {
                Section(engine.source.displayName) {
                    Button("Remove file") { engine.useSynthesisedBacking() }
                }
            }
        } label: {
            Image(systemName: engine.source.isFile ? "waveform" : "guitars")
                .font(Theme.label(15, weight: .semibold))
                .foregroundStyle(engine.source.isFile ? Theme.accent : Theme.inkSecondary)
                .padding(8)
        }
    }

    /// Ties the chart to the recording.
    ///
    /// A recording has an intro and a count-off; the chart starts at bar one.
    /// The offset between them is the only thing standing between a chart that
    /// follows the song and one that is uselessly adrift, and it cannot be
    /// guessed — so it is set by ear, on the first beat.
    private var alignmentBar: some View {
        HStack(spacing: 10) {
            Button {
                engine.markAlignmentHere()
            } label: {
                Text("Set beat 1")
                    .font(Theme.label(12, weight: .semibold))
                    .foregroundStyle(Theme.card)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Theme.accent))
            }

            Button { engine.nudgeAlignment(by: -0.05) } label: {
                Image(systemName: "minus").font(Theme.label(12, weight: .bold))
            }
            Text(String(format: "%+.2fs", engine.alignmentOffset))
                .font(Theme.label(12, weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.inkSecondary)
                .frame(minWidth: 54)
            Button { engine.nudgeAlignment(by: 0.05) } label: {
                Image(systemName: "plus").font(Theme.label(12, weight: .bold))
            }
        }
        .foregroundStyle(Theme.inkSecondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(Theme.card)
                .shadow(color: Theme.ink.opacity(0.12), radius: 10, x: 0, y: 3)
        )
        .padding(.trailing, Theme.Metrics.pagePadding)
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        guard case let .success(urls) = result, let url = urls.first else { return }

        // Files chosen through the picker live outside the sandbox, so access
        // has to be claimed for the read and released straight after.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        engine.useFile(url: url, name: url.deletingPathExtension().lastPathComponent)
        rebuildSheet()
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
            VStack(spacing: 0) {
                Text(engine.capo == 0 ? "No capo" : "Capo \(engine.capo)")
                    .font(Theme.label(13, weight: .semibold))
                    .foregroundStyle(engine.capo == 0 ? Theme.inkSecondary : Theme.accent)
                // Says what the capo actually did. Without this the control
                // changes the diagrams and gives no reason why.
                if engine.capo > 0, let shape = firstShapeName {
                    Text("shapes in \(shape)")
                        .font(Theme.label(10, weight: .regular))
                        .foregroundStyle(Theme.inkTertiary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .strokeBorder(engine.capo > 0 ? Theme.accent.opacity(0.35) : Theme.hairline, lineWidth: 1)
                    .background(Capsule().fill(Theme.card))
            )
        }
    }

    /// Key the player frets in, which differs from the sounding key under a capo.
    private var firstShapeName: String? {
        engine.timeline?.chordChanges.first?.shape.name(preferFlats: true)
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
