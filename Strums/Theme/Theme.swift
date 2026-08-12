import SwiftUI

/// The app's visual language.
///
/// Deliberately not system defaults. The reference app reads as printed paper —
/// a warm ground rather than white, brown ink rather than black, and an
/// editorial serif for anything display-sized. A chord sheet is a document, and
/// it should feel like one.
///
/// Colours are literal rather than semantic system colours because the paper
/// ground is the identity: letting it become a system background in dark mode
/// would take the app's character with it.
enum Theme {

    // MARK: - Colour

    /// Page ground. Never white.
    static let paper = Color(red: 0.961, green: 0.945, blue: 0.910)
    /// Raised surfaces — cards, the filmstrip, sheets.
    static let card = Color(red: 0.996, green: 0.992, blue: 0.980)
    /// A warmer band used behind the active region of a sheet.
    static let wheat = Color(red: 0.925, green: 0.890, blue: 0.808)

    /// Primary text. Espresso, not black.
    static let ink = Color(red: 0.231, green: 0.169, blue: 0.106)
    static let inkSecondary = Color(red: 0.404, green: 0.322, blue: 0.231)
    static let inkTertiary = Color(red: 0.573, green: 0.502, blue: 0.412)
    /// Lyrics that have gone past, or are still far ahead.
    static let inkFaint = Color(red: 0.714, green: 0.663, blue: 0.588)

    /// Single warm accent, used sparingly.
    static let accent = Color(red: 0.804, green: 0.310, blue: 0.208)
    static let accentSoft = Color(red: 0.949, green: 0.878, blue: 0.847)

    static let hairline = Color(red: 0.855, green: 0.827, blue: 0.769)

    // MARK: - Type

    /// Display serif. New York ships with the system, so it stands in for the
    /// licensed serif until fonts are settled.
    static func display(_ size: CGFloat, italic: Bool = false) -> Font {
        let base = Font.system(size: size, weight: .bold, design: .serif)
        return italic ? base.italic() : base
    }

    /// Interface sans, for labels and controls.
    static func label(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    /// Lyrics. Slightly larger and looser than UI text, because they are read
    /// while looking away at a fretboard.
    static func lyric(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// Chord names. Rounded and heavy so they read at a glance.
    static func chord(_ size: CGFloat) -> Font {
        .system(size: size, weight: .bold, design: .rounded)
    }

    // MARK: - Metrics

    enum Metrics {
        static let cardRadius: CGFloat = 18
        static let pillRadius: CGFloat = 14
        static let pagePadding: CGFloat = 20
    }
}

extension View {
    /// Applies the paper ground, ignoring safe areas so it reaches the edges.
    func paperBackground() -> some View {
        background(Theme.paper.ignoresSafeArea())
    }

    /// A raised card in the app's idiom.
    func cardSurface(radius: CGFloat = Theme.Metrics.cardRadius) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Theme.card)
                .shadow(color: Theme.ink.opacity(0.07), radius: 8, x: 0, y: 3)
        )
    }
}
