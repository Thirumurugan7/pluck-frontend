import ChordKit
import SongKit
import SwiftUI

/// App shell: a floating pill bar over whichever screen is showing.
///
/// A floating bar rather than a system tab bar so the paper ground runs to the
/// bottom edge of the screen instead of stopping at a panel of chrome.
struct RootView: View {
    enum Tab: String, CaseIterable {
        case songs, add, tuner

        var icon: String {
            switch self {
            case .songs: "music.note.list"
            case .add: "plus"
            case .tuner: "tuningfork"
            }
        }

        var title: String {
            switch self {
            case .songs: "Songs"
            case .add: "Add"
            case .tuner: "Tuner"
            }
        }
    }

    @State private var tab: Tab = .songs
    @State private var library = SongLibrary()
    /// Songs pushed on top of the library. Owned here rather than inside the
    /// list so the shell knows when a song is open — the tab bar floats above
    /// everything, and without this it sits on top of the player.
    @State private var songPath: [LibraryEntry] = []

    var body: some View {
        if LaunchOptions.opensPlayerDirectly {
            NavigationStack {
                PlayerView(song: DemoContent.song, autoPlay: true)
            }
        } else if LaunchOptions.opensTunerDirectly {
            TunerView()
        } else {
            shell
        }
    }

    private var shell: some View {
        ZStack(alignment: .bottom) {
            Theme.paper.ignoresSafeArea()

            Group {
                switch tab {
                case .songs:
                    NavigationStack(path: $songPath) {
                        SongLibraryView(library: library)
                            .navigationDestination(for: LibraryEntry.self) { entry in
                                PlayerView(
                                    song: entry.song,
                                    audioURL: library.audioURL(for: entry),
                                    initialAlignment: entry.alignment
                                )
                            }
                    }
                case .add:
                    ImportView(library: library) { entry in
                        // Land on the song that was just made, rather than
                        // leaving it to be found in a list.
                        tab = .songs
                        songPath = [entry]
                    }
                case .tuner:
                    TunerView()
                }
            }

            // Hidden while a song is open: it is a root-level control, and
            // floating it over the player covered the chart.
            if songPath.isEmpty {
                tabBar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.22), value: songPath.isEmpty)
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases, id: \.rawValue) { candidate in
                Button {
                    tab = candidate
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: candidate.icon)
                            .font(Theme.label(15, weight: .semibold))
                        if tab == candidate {
                            Text(candidate.title)
                                .font(Theme.label(14, weight: .semibold))
                        }
                    }
                    .foregroundStyle(tab == candidate ? Theme.card : Theme.inkSecondary)
                    .padding(.horizontal, tab == candidate ? 16 : 14)
                    .padding(.vertical, 10)
                    .background(
                        Capsule().fill(tab == candidate ? Theme.accent : .clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background(
            Capsule()
                .fill(Theme.card)
                .shadow(color: Theme.ink.opacity(0.15), radius: 14, x: 0, y: 5)
        )
        .padding(.bottom, 18)
        .animation(.snappy(duration: 0.24), value: tab)
    }
}

/// The collection.
struct SongLibraryView: View {
    let library: SongLibrary

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Songs")
                        .font(Theme.display(32))
                        .foregroundStyle(Theme.ink)
                    Text("Play along with chords and lyrics")
                        .font(Theme.label(14, weight: .regular))
                        .foregroundStyle(Theme.inkTertiary)
                }
                .padding(.top, 8)

                ForEach(library.sorted) { entry in
                    NavigationLink(value: entry) {
                        row(entry)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.Metrics.pagePadding)
            .padding(.bottom, 110)
        }
        .paperBackground()
        .toolbar(.hidden, for: .navigationBar)
    }

    private func row(_ entry: LibraryEntry) -> some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(entry.audioFileName == nil ? Theme.wheat : Theme.accentSoft)
                .frame(width: 54, height: 54)
                .overlay(
                    Image(systemName: entry.audioFileName == nil ? "guitars" : "waveform")
                        .font(.system(size: 20))
                        .foregroundStyle(
                            entry.audioFileName == nil ? Theme.inkSecondary : Theme.accent
                        )
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.song.title)
                    .font(Theme.label(17, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text("\(entry.song.artist) · \(Int(entry.song.tempo)) BPM")
                        .font(Theme.label(12, weight: .regular))
                        .foregroundStyle(Theme.inkTertiary)

                    // Generated charts say so. A guess presented as a fact is
                    // how a wrong chord becomes the user's problem instead of
                    // something they know to check.
                    if entry.song.provenance != .authored {
                        Text(entry.song.provenance == .generated ? "Draft" : "Edited")
                            .font(Theme.label(10, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.accentSoft))
                    }
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(Theme.label(13, weight: .semibold))
                .foregroundStyle(Theme.inkFaint)
        }
        .padding(14)
        .cardSurface()
    }
}

#Preview {
    RootView()
}
