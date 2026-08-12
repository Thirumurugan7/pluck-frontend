import ChordKit
import SongKit
import SwiftUI

/// App shell: a floating pill bar over whichever screen is showing.
///
/// A floating bar rather than a system tab bar so the paper ground runs to the
/// bottom edge of the screen instead of stopping at a panel of chrome.
struct RootView: View {
    enum Tab: String, CaseIterable {
        case songs, tuner

        var icon: String {
            switch self {
            case .songs: "music.note.list"
            case .tuner: "tuningfork"
            }
        }

        var title: String {
            switch self {
            case .songs: "Songs"
            case .tuner: "Tuner"
            }
        }
    }

    @State private var tab: Tab = .songs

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
                    NavigationStack { SongLibraryView() }
                case .tuner:
                    TunerView()
                }
            }

            tabBar
        }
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

/// The song list.
struct SongLibraryView: View {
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

                ForEach(DemoContent.library) { song in
                    NavigationLink {
                        PlayerView(song: song)
                    } label: {
                        songRow(song)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.Metrics.pagePadding)
            .padding(.bottom, 100)
        }
        .paperBackground()
        .toolbar(.hidden, for: .navigationBar)
    }

    private func songRow(_ song: Song) -> some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.wheat)
                .frame(width: 54, height: 54)
                .overlay(
                    Image(systemName: "guitars")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.inkSecondary)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(Theme.label(17, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("\(song.artist) · \(Int(song.tempo)) BPM · \(song.sections.count) sections")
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
}

#Preview {
    RootView()
}
