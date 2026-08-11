import ChordKit
import SongKit
import SwiftUI

/// The scrolling lane: chords fall toward a fixed hit line at the bottom.
///
/// One `Canvas` rather than a stack of moving views. At sixty frames a second
/// with a dozen chords, beat lines and strum marks on screen, a view hierarchy
/// spends its time diffing and laying out; a canvas just draws. The playhead
/// comes from the audio engine, so what is on screen is the true position of
/// the waveform rather than an animation running alongside it.
struct FallingChordsView: View {
    let timeline: Timeline
    let currentTime: TimeInterval
    /// How far ahead the lane shows. Smaller feels faster and more urgent.
    var lookaheadSeconds: TimeInterval = 4.0

    var body: some View {
        Canvas { context, size in
            draw(in: context, size: size)
        }
    }

    private func draw(in context: GraphicsContext, size: CGSize) {
        let hitLineY = size.height * 0.78
        let pixelsPerSecond = hitLineY / lookaheadSeconds

        /// Vertical position for a moment in time. The hit line is now; the
        /// future is above it and falls toward it.
        func y(for time: TimeInterval) -> CGFloat {
            hitLineY - CGFloat(time - currentTime) * pixelsPerSecond
        }

        let window = (currentTime - 0.6)..<(currentTime + lookaheadSeconds)
        let visible = timeline.events(in: window)

        // Beat lines, so the grid the chords sit on is legible.
        for timed in visible {
            guard case let .beat(_, isDownbeat) = timed.event else { continue }
            let lineY = y(for: timed.time)
            var line = Path()
            line.move(to: CGPoint(x: 0, y: lineY))
            line.addLine(to: CGPoint(x: size.width, y: lineY))
            context.stroke(
                line,
                with: .color(.primary.opacity(isDownbeat ? 0.16 : 0.07)),
                lineWidth: isDownbeat ? 1.5 : 1
            )
        }

        // Strum marks down the right-hand gutter: direction and weight.
        let gutterX = size.width - 26
        for timed in visible {
            guard case let .strum(direction, accent) = timed.event else { continue }
            let markY = y(for: timed.time)
            let reached = timed.time <= currentTime
            let colour = Color.accentColor.opacity(reached ? 0.25 : (accent ? 0.9 : 0.5))
            let height: CGFloat = accent ? 13 : 9

            switch direction {
            case .down, .up:
                var arrow = Path()
                let tip = direction == .down ? markY + height / 2 : markY - height / 2
                let tail = direction == .down ? markY - height / 2 : markY + height / 2
                arrow.move(to: CGPoint(x: gutterX, y: tail))
                arrow.addLine(to: CGPoint(x: gutterX, y: tip))
                arrow.move(to: CGPoint(x: gutterX - 4, y: tip - (direction == .down ? 4 : -4)))
                arrow.addLine(to: CGPoint(x: gutterX, y: tip))
                arrow.addLine(to: CGPoint(x: gutterX + 4, y: tip - (direction == .down ? 4 : -4)))
                context.stroke(arrow, with: .color(colour), lineWidth: 2)
            case .mute:
                var cross = Path()
                cross.move(to: CGPoint(x: gutterX - 4, y: markY - 4))
                cross.addLine(to: CGPoint(x: gutterX + 4, y: markY + 4))
                cross.move(to: CGPoint(x: gutterX + 4, y: markY - 4))
                cross.addLine(to: CGPoint(x: gutterX - 4, y: markY + 4))
                context.stroke(cross, with: .color(colour), lineWidth: 2)
            case .rest:
                continue
            }
        }

        // The hit line itself.
        var hitLine = Path()
        hitLine.move(to: CGPoint(x: 0, y: hitLineY))
        hitLine.addLine(to: CGPoint(x: size.width, y: hitLineY))
        context.stroke(hitLine, with: .color(.accentColor.opacity(0.85)), lineWidth: 2)

        // Chord pills last, so they sit above the grid.
        let changes = timeline.chordChanges
        for change in changes where window.contains(change.time) {
            let pillY = y(for: change.time)
            let reached = change.time <= currentTime
            let name = change.shape.name()

            let pillWidth: CGFloat = max(58, CGFloat(name.count) * 15 + 26)
            let pillHeight: CGFloat = 40
            let rect = CGRect(
                x: 18,
                y: pillY - pillHeight / 2,
                width: pillWidth,
                height: pillHeight
            )

            let pill = Path(roundedRect: rect, cornerRadius: 12)
            context.fill(
                pill,
                with: .color(reached ? Color.accentColor.opacity(0.22) : Color.accentColor)
            )

            context.draw(
                Text(name)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundColor(reached ? .accentColor : .white),
                at: CGPoint(x: rect.midX, y: rect.midY)
            )
        }
    }
}
