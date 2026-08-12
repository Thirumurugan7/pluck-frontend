import AudioEngineKit
import RecognitionKit
import SongKit
import SwiftUI
import UniformTypeIdentifiers

/// Turns a recording you own into a chart in the collection.
///
/// The analysis is presented as a first draft rather than an answer — it is a
/// guess made from audio, and saying so up front is the difference between a
/// useful starting point and a broken feature.
struct ImportView: View {
    let library: SongLibrary
    /// Called with the saved entry so the caller can open it.
    var onSaved: (LibraryEntry) -> Void = { _ in }

    @State private var stage: Stage = .idle
    @State private var isChoosingFile = false
    @State private var title = ""
    @State private var artist = ""

    enum Stage: Equatable {
        case idle
        case working(String)
        case ready(Draft)
        case failed(String)
    }

    struct Draft: Equatable {
        let song: Song
        let audioFileName: String
        let bpm: Double
        let confidence: Double
        let leadIn: TimeInterval
        let chordCount: Int
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                headline

                switch stage {
                case .idle:
                    chooseCard
                case let .working(message):
                    workingCard(message)
                case let .ready(draft):
                    draftCard(draft)
                case let .failed(message):
                    failureCard(message)
                }
            }
            .padding(.horizontal, Theme.Metrics.pagePadding)
            .padding(.top, 8)
            .padding(.bottom, 110)
        }
        .paperBackground()
        .fileImporter(
            isPresented: $isChoosingFile,
            allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav, .aiff],
            allowsMultipleSelection: false
        ) { result in
            if case let .success(urls) = result, let url = urls.first {
                analyse(url)
            }
        }
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Add a song")
                .font(Theme.display(32))
                .foregroundStyle(Theme.ink)
            Text("Get the chords for a recording you own")
                .font(Theme.label(14, weight: .regular))
                .foregroundStyle(Theme.inkTertiary)
        }
    }

    private var chooseCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                isChoosingFile = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "waveform")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.accentSoft))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Choose an audio file")
                            .font(Theme.label(16, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Text("MP3, M4A, WAV or AIFF from Files")
                            .font(Theme.label(12, weight: .regular))
                            .foregroundStyle(Theme.inkTertiary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(Theme.label(13, weight: .semibold))
                        .foregroundStyle(Theme.inkFaint)
                }
                .padding(14)
                .cardSurface()
            }
            .buttonStyle(.plain)

            Text("Strums works out the tempo and the chords from the recording itself. It never uploads your file — the whole analysis happens on this device.")
                .font(Theme.label(12, weight: .regular))
                .foregroundStyle(Theme.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func workingCard(_ message: String) -> some View {
        HStack(spacing: 14) {
            ProgressView().tint(Theme.accent)
            Text(message)
                .font(Theme.label(15, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
            Spacer()
        }
        .padding(18)
        .cardSurface()
    }

    private func draftCard(_ draft: Draft) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("First draft")
                    .font(Theme.label(11, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(Theme.inkTertiary)

                HStack(spacing: 18) {
                    stat("\(Int(draft.bpm.rounded()))", "BPM")
                    stat("\(draft.chordCount)", "chords")
                    stat("\(Int((draft.confidence * 100).rounded()))%", "match")
                }

                Text(confidenceNote(draft.confidence))
                    .font(Theme.label(12, weight: .regular))
                    .foregroundStyle(Theme.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface()

            VStack(alignment: .leading, spacing: 8) {
                labelledField("Title", text: $title)
                labelledField("Artist", text: $artist)
            }

            Button {
                save(draft)
            } label: {
                Text("Add to my songs")
                    .font(Theme.label(15, weight: .semibold))
                    .foregroundStyle(Theme.card)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Theme.accent)
                    )
            }
            .buttonStyle(.plain)

            Button("Start over") { stage = .idle }
                .font(Theme.label(13, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)
                .frame(maxWidth: .infinity)
        }
    }

    private func stat(_ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(Theme.display(22))
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
            Text(caption)
                .font(Theme.label(11, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)
        }
    }

    private func labelledField(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(Theme.label(10, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(Theme.inkTertiary)
            TextField(label, text: text)
                .font(Theme.label(15, weight: .medium))
                .foregroundStyle(Theme.ink)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 1)
                )
        }
    }

    /// Says plainly how much to trust the result.
    private func confidenceNote(_ confidence: Double) -> String {
        switch confidence {
        case ..<0.55:
            "The recording is dense or quiet, so expect several wrong chords. Open it and correct them with the pencil."
        case ..<0.75:
            "A reasonable read. Check it through and fix anything that sounds off."
        default:
            "The chords came through clearly. Still worth a listen before you trust it."
        }
    }

    private func failureCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(message)
                .font(Theme.label(14, weight: .medium))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Button("Try another file") { stage = .idle }
                .font(Theme.label(14, weight: .semibold))
                .foregroundStyle(Theme.accent)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    // MARK: - Work

    private func analyse(_ url: URL) {
        let suggestedTitle = url.deletingPathExtension().lastPathComponent
        stage = .working("Copying the recording…")

        Task {
            do {
                let fileName = try library.storeAudio(from: url)
                guard let stored = library.audioURL(
                    for: LibraryEntry(song: DemoContent.song, audioFileName: fileName)
                ) else {
                    stage = .failed("The file could not be saved.")
                    return
                }

                stage = .working("Listening for the beat and the chords…")

                // Off the main actor: a few minutes of audio is several seconds
                // of transform work, and doing it inline would freeze the screen
                // that is meant to be reporting progress.
                let outcome = try await Task.detached(priority: .userInitiated) {
                    let samples = try FileAudioSource(url: stored).loadSamples(sampleRate: 44_100)
                    return try ChartRecogniser().recognise(
                        samples: samples,
                        sampleRate: 44_100,
                        title: suggestedTitle,
                        artist: "Unknown"
                    )
                }.value

                title = suggestedTitle
                artist = ""
                stage = .ready(
                    Draft(
                        song: outcome.song,
                        audioFileName: fileName,
                        bpm: outcome.bpm,
                        confidence: outcome.confidence,
                        leadIn: outcome.leadIn,
                        chordCount: outcome.song.distinctChords.count
                    )
                )
            } catch {
                stage = .failed(error.localizedDescription)
            }
        }
    }

    private func save(_ draft: Draft) {
        let named = Song(
            id: draft.song.id,
            title: title.isEmpty ? draft.song.title : title,
            artist: artist.isEmpty ? "Unknown" : artist,
            tempo: draft.song.tempo,
            timeSignature: draft.song.timeSignature,
            capo: draft.song.capo,
            sections: draft.song.sections,
            provenance: draft.song.provenance
        )

        let entry = LibraryEntry(
            song: named,
            audioFileName: draft.audioFileName,
            // The chart starts at bar one; the recording may not. The detected
            // lead-in lines them up without the player having to ask.
            alignment: draft.leadIn,
            confidence: draft.confidence
        )
        library.add(entry)
        stage = .idle
        onSaved(entry)
    }
}
