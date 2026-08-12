import SongKit
import SwiftUI

/// The strumming pattern for the part being played, with the current
/// subdivision lit as it passes.
///
/// A chord sheet tells you *what* to play and nothing about *how*. The pattern
/// is the difference between the right chords and the right song, and it is the
/// thing a learner is usually missing. Written in the notation guitarists
/// already use — arrows for direction, a cross for a muted chuck, a dot for a
/// rest — with the count underneath so it can be read aloud.
struct StrummingPatternView: View {
    let pattern: StrummingPattern?
    let sectionName: String
    /// Beats elapsed since the section began. Drives the highlight.
    let beatsIntoSection: Double
    let isPlaying: Bool
    /// Sets the pattern for the song. A recognised chart arrives without one,
    /// because nothing in the audio says how it was strummed.
    var onChoosePattern: ((String?) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(sectionName.uppercased())
                    .font(Theme.label(11, weight: .bold))
                    .foregroundStyle(Theme.inkTertiary)
                    .tracking(0.8)

                patternPicker

                Spacer()
            }

            if let pattern {
                steps(for: pattern)
            } else {
                Text("Tap “Pick a pattern” to add a strumming rhythm.")
                    .font(Theme.label(12, weight: .regular))
                    .foregroundStyle(Theme.inkTertiary)
            }
        }
        .padding(.horizontal, Theme.Metrics.pagePadding)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var patternPicker: some View {
        if let onChoosePattern {
            Menu {
                ForEach(StrummingPattern.builtIn) { option in
                    Button {
                        onChoosePattern(option.id)
                    } label: {
                        Text("\(option.name)   \(option.notation)")
                    }
                }
                if pattern != nil {
                    Divider()
                    Button("No pattern") { onChoosePattern(nil) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(pattern?.name ?? "Pick a pattern")
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                .font(Theme.label(11, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Theme.accentSoft))
            }
        } else if let pattern {
            Text(pattern.name)
                .font(Theme.label(11, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(Theme.accentSoft))
        }
    }

    /// Index of the step currently sounding, or nil when stopped.
    private func activeStep(in pattern: StrummingPattern) -> Int? {
        guard isPlaying, beatsIntoSection >= 0 else { return nil }
        let cycle = pattern.beatsPerCycle
        guard cycle > 0 else { return nil }
        let position = beatsIntoSection.truncatingRemainder(dividingBy: cycle)
        let step = Int(position * Double(pattern.subdivision))
        return step < pattern.steps.count ? step : nil
    }

    private func steps(for pattern: StrummingPattern) -> some View {
        let active = activeStep(in: pattern)

        return HStack(spacing: 0) {
            ForEach(Array(pattern.steps.enumerated()), id: \.offset) { index, step in
                VStack(spacing: 5) {
                    glyph(for: step, isActive: index == active)
                        .frame(height: 22)

                    Text(count(for: index, subdivision: pattern.subdivision))
                        .font(Theme.label(10, weight: .medium))
                        .foregroundStyle(index == active ? Theme.accent : Theme.inkFaint)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(index == active ? Theme.accentSoft.opacity(0.7) : .clear)
                )
                .animation(.easeOut(duration: 0.08), value: active)
            }
        }
    }

    @ViewBuilder
    private func glyph(for step: StrumStep, isActive: Bool) -> some View {
        let colour: Color = isActive
            ? Theme.accent
            : (step.isSounded ? Theme.ink : Theme.inkFaint)

        switch step.direction {
        case .down:
            Image(systemName: "arrow.down")
                .font(.system(size: step.accent ? 18 : 14, weight: step.accent ? .bold : .medium))
                .foregroundStyle(colour)
        case .up:
            Image(systemName: "arrow.up")
                .font(.system(size: step.accent ? 18 : 14, weight: step.accent ? .bold : .medium))
                .foregroundStyle(colour)
        case .mute:
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(colour)
        case .rest:
            Circle()
                .fill(Theme.inkFaint.opacity(0.4))
                .frame(width: 4, height: 4)
        }
    }

    /// "1 & 2 & 3 & 4 &" for eighths, "1 e & a" for sixteenths — how a teacher
    /// counts it out loud.
    private func count(for index: Int, subdivision: Int) -> String {
        let beat = index / subdivision + 1
        let within = index % subdivision
        if within == 0 { return "\(beat)" }
        switch subdivision {
        case 2: return "&"
        case 4: return ["", "e", "&", "a"][within]
        default: return "·"
        }
    }
}
