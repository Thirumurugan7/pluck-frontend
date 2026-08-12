import ChordKit
import SongKit
import SwiftUI

/// Changes one chord in a chart.
///
/// Every transcription is a guess, and the person holding the guitar can hear
/// when it is wrong. This is where they say so.
struct ChordEditSheet: View {

    /// How far a change reaches.
    enum Scope: String, CaseIterable {
        case here, everywhere

        var label: String {
            switch self {
            case .here: "Just here"
            case .everywhere: "Every time"
            }
        }
    }

    let current: Chord
    /// Chords already used in this chart, offered first.
    let inChart: [Chord]
    let onChange: (Chord, Scope) -> Void
    let onDelete: () -> Void
    let onInsert: (Chord) -> Void

    @State private var scope: Scope = .here
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private let roots = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    private let qualities = ["", "m", "7", "m7", "maj7", "sus4"]

    private var allChords: [Chord] {
        roots.flatMap { root in
            qualities.compactMap { Chord(symbol: root + $0) }
        }
    }

    private var results: [Chord] {
        let trimmed = search.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return allChords }
        return allChords.filter {
            $0.name().localizedCaseInsensitiveContains(trimmed)
                || $0.name(preferFlats: true).localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    scopePicker

                    if !inChart.isEmpty, search.isEmpty {
                        section("In this song") {
                            grid(inChart)
                        }
                    }

                    section("All chords") {
                        grid(results)
                    }

                    destructiveActions
                }
                .padding(Theme.Metrics.pagePadding)
                .padding(.bottom, 30)
            }
            .background(Theme.paper)
            .searchable(text: $search, prompt: "Find a chord")
            .navigationTitle("Change \(current.name())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
        }
    }

    private var scopePicker: some View {
        VStack(alignment: .leading, spacing: 7) {
            Picker("Scope", selection: $scope) {
                ForEach(Scope.allCases, id: \.rawValue) { option in
                    Text(option.label).tag(option)
                }
            }
            .pickerStyle(.segmented)

            // A recogniser that mishears a chord mishears it every time, so
            // fixing all of them at once is usually what is wanted — but only
            // the person listening can say.
            Text(scope == .everywhere
                 ? "Changes all \(occurrenceCount) places \(current.name()) appears."
                 : "Changes this one chord only.")
                .font(Theme.label(12, weight: .regular))
                .foregroundStyle(Theme.inkTertiary)
        }
    }

    private var occurrenceCount: Int {
        max(1, inChart.filter { $0 == current }.count)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(Theme.label(11, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(Theme.inkTertiary)
            content()
        }
    }

    private func grid(_ chords: [Chord]) -> some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4),
            spacing: 8
        ) {
            ForEach(chords, id: \.self) { chord in
                Button {
                    onChange(chord, scope)
                    dismiss()
                } label: {
                    Text(chord.name())
                        .font(Theme.chord(16))
                        .foregroundStyle(chord == current ? Theme.card : Theme.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(chord == current ? Theme.accent : Theme.card)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Theme.hairline, lineWidth: chord == current ? 0 : 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var destructiveActions: some View {
        VStack(spacing: 10) {
            Button {
                onInsert(current)
                dismiss()
            } label: {
                Label("Add another chord after this", systemImage: "plus")
                    .font(Theme.label(14, weight: .semibold))
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Theme.hairline, lineWidth: 1)
                    )
            }

            Button {
                onDelete()
                dismiss()
            } label: {
                Label("Remove this chord", systemImage: "trash")
                    .font(Theme.label(14, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Theme.accentSoft)
                    )
            }
        }
        .buttonStyle(.plain)
    }
}
