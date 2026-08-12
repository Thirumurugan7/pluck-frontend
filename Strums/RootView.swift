import ChordKit
import SongKit
import SwiftUI

/// Song library. A placeholder for the home screen, but already the real
/// entry point into the player.
struct RootView: View {
    var body: some View {
        NavigationStack {
            if LaunchOptions.opensPlayerDirectly {
                PlayerView(song: DemoContent.song, autoPlay: true)
            } else {
                library
            }
        }
    }

    private var library: some View {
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
            .padding(.bottom, 40)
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
