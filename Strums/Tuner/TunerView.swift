import ListenKit
import SwiftUI

/// The tuner: play a string, see how far off it is.
///
/// Built around one question — sharp or flat, and by how much — so the needle
/// gets the room and everything else stays out of its way.
struct TunerView: View {
    @State private var engine = TunerEngine()

    var body: some View {
        VStack(spacing: 0) {
            header

            // Capped rather than a free spacer: sharing the slack evenly with
            // the one below pushed the note into the middle of the screen and
            // left the top third empty.
            Spacer(minLength: 0).frame(maxHeight: 54)

            noteDisplay
                .frame(maxWidth: .infinity)

            centsDial
                .padding(.horizontal, Theme.Metrics.pagePadding)
                .padding(.top, 10)

            Spacer(minLength: 0)

            stringRow
                .padding(.bottom, 22)

            statusFooter
                .padding(.bottom, 96)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .paperBackground()
        .onAppear { engine.start() }
        .onDisappear { engine.stop() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Tuner")
                .font(Theme.display(32))
                .foregroundStyle(Theme.ink)
            Text("Standard tuning · E A D G B E")
                .font(Theme.label(13, weight: .regular))
                .foregroundStyle(Theme.inkTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Metrics.pagePadding)
        .padding(.top, 8)
    }

    // MARK: - Note

    private var noteDisplay: some View {
        VStack(spacing: 2) {
            Text(engine.reading?.noteName ?? "—")
                .font(.system(size: 108, weight: .bold, design: .serif))
                .foregroundStyle(tintForReading)
                .contentTransition(.numericText())
                .animation(.easeOut(duration: 0.18), value: engine.reading?.noteName)

            if let reading = engine.reading {
                Text(String(format: "%.1f Hz", reading.frequency))
                    .font(Theme.label(14, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.inkTertiary)
            } else {
                Text("Play a string")
                    .font(Theme.label(14, weight: .regular))
                    .foregroundStyle(Theme.inkFaint)
            }
        }
    }

    /// Cents relative to the string being tuned when one is identified, and to
    /// the nearest chromatic note otherwise. A B string tuned a semitone sharp
    /// is a chromatically perfect C, which is no help to someone turning a peg.
    private var offset: Double? {
        guard let reading = engine.reading else { return nil }
        return reading.centsFromString ?? reading.cents
    }

    private var isInTune: Bool {
        guard let offset else { return false }
        return abs(offset) <= TunerReading.inTuneCents
    }

    private var tintForReading: Color {
        guard engine.reading != nil else { return Theme.inkFaint }
        return isInTune ? Theme.accent : Theme.ink
    }

    // MARK: - Dial

    private var centsDial: some View {
        // The readout is a text view rather than something drawn into the
        // canvas: drawn inside, it sat below the canvas's own height and the
        // bottom half was clipped away.
        VStack(spacing: 12) {
            dialCanvas
                .frame(height: 74)

            Text(readoutLabel)
                .font(Theme.label(14, weight: .semibold))
                .foregroundStyle(engine.reading == nil
                    ? Theme.inkFaint
                    : (isInTune ? Theme.accent : Theme.inkSecondary))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.easeOut(duration: 0.15), value: readoutLabel)
        }
    }

    private var readoutLabel: String {
        guard let offset else { return "—" }
        if isInTune { return "In tune" }
        let clamped = max(-50, min(50, offset))
        return clamped < 0
            ? String(format: "%.0f cents flat", -clamped)
            : String(format: "%.0f cents sharp", clamped)
    }

    private var dialCanvas: some View {
        Canvas { context, size in
            let midX = size.width / 2
            let baseY = size.height - 20
            let span = size.width * 0.42
            // Beyond this the reading is a different note, not a tuning error.
            let range = 50.0

            // Ticks every 10 cents, taller at the ends and centre.
            for tick in stride(from: -range, through: range, by: 10) {
                let x = midX + CGFloat(tick / range) * span
                let isCentre = tick == 0
                let height: CGFloat = isCentre ? 26 : (abs(tick) == range ? 18 : 11)
                var path = Path()
                path.move(to: CGPoint(x: x, y: baseY - height))
                path.addLine(to: CGPoint(x: x, y: baseY))
                context.stroke(
                    path,
                    with: .color(isCentre ? Theme.accent.opacity(0.85) : Theme.ink.opacity(0.22)),
                    lineWidth: isCentre ? 2.5 : 1
                )
            }

            var baseline = Path()
            baseline.move(to: CGPoint(x: midX - span, y: baseY))
            baseline.addLine(to: CGPoint(x: midX + span, y: baseY))
            context.stroke(baseline, with: .color(Theme.hairline), lineWidth: 1)

            context.draw(
                Text("♭").font(Theme.label(15, weight: .semibold)).foregroundColor(Theme.inkTertiary),
                at: CGPoint(x: midX - span - 16, y: baseY - 8)
            )
            context.draw(
                Text("♯").font(Theme.label(15, weight: .semibold)).foregroundColor(Theme.inkTertiary),
                at: CGPoint(x: midX + span + 16, y: baseY - 8)
            )

            guard let offset else { return }
            let clamped = max(-range, min(range, offset))
            let x = midX + CGFloat(clamped / range) * span

            var needle = Path()
            needle.move(to: CGPoint(x: x, y: baseY - 40))
            needle.addLine(to: CGPoint(x: x, y: baseY + 8))
            context.stroke(
                needle,
                with: .color(isInTune ? Theme.accent : Theme.ink),
                style: StrokeStyle(lineWidth: 3, lineCap: .round)
            )

            let dot = Path(
                ellipseIn: CGRect(x: x - 6, y: baseY + 6, width: 12, height: 12)
            )
            context.fill(dot, with: .color(isInTune ? Theme.accent : Theme.ink))
        }
        .animation(.easeOut(duration: 0.12), value: offset)
    }

    // MARK: - Strings

    private var stringRow: some View {
        HStack(spacing: 10) {
            ForEach(GuitarString.allCases, id: \.rawValue) { string in
                let isTarget = engine.reading?.nearestString == string
                VStack(spacing: 5) {
                    Text(string.name)
                        .font(Theme.chord(17))
                        .foregroundStyle(isTarget ? Theme.card : Theme.inkSecondary)
                        .frame(width: 44, height: 44)
                        .background(
                            Circle().fill(
                                isTarget
                                    ? (isInTune ? Theme.accent : Theme.ink)
                                    : Theme.card
                            )
                        )
                        .overlay(
                            Circle().strokeBorder(
                                isTarget ? .clear : Theme.hairline,
                                lineWidth: 1
                            )
                        )
                    Text(String(format: "%.0f", string.frequency))
                        .font(Theme.label(10, weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.inkFaint)
                }
                .animation(.easeOut(duration: 0.2), value: isTarget)
            }
        }
    }

    // MARK: - Status

    @ViewBuilder
    private var statusFooter: some View {
        switch engine.status {
        case .listening:
            HStack(spacing: 8) {
                // Level meter, so silence is visibly silence rather than a
                // tuner that might be broken.
                Capsule()
                    .fill(Theme.hairline)
                    .frame(width: 90, height: 4)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(Theme.accent.opacity(0.8))
                            .frame(width: 90 * engine.level, height: 4)
                    }
                Text("Listening")
                    .font(Theme.label(12, weight: .medium))
                    .foregroundStyle(Theme.inkTertiary)
            }

        case .denied:
            VStack(spacing: 6) {
                Text("Microphone access is off")
                    .font(Theme.label(14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("Turn it on in Settings › Privacy › Microphone to use the tuner.")
                    .font(Theme.label(12, weight: .regular))
                    .foregroundStyle(Theme.inkTertiary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 40)

        case let .failed(message):
            Text(message)
                .font(Theme.label(12, weight: .regular))
                .foregroundStyle(Theme.inkTertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

        case .idle:
            Text("Starting…")
                .font(Theme.label(12, weight: .regular))
                .foregroundStyle(Theme.inkFaint)
        }
    }
}

#Preview {
    TunerView()
}
