import ChordKit
import SwiftUI

/// A chord box: six strings, five frets, dots where fingers go.
///
/// Drawn rather than assembled from subviews because a diagram is a single
/// piece of notation, and because the player shows several at once while
/// scrolling — one `Canvas` per diagram costs far less than dozens of shapes.
struct ChordDiagramView: View {
    let chord: Chord
    let voicing: Voicing?
    var showsName = true

    private let visibleFrets = 5

    var body: some View {
        VStack(spacing: 6) {
            if showsName {
                Text(chord.name())
                    .font(Theme.chord(17))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
            }

            if let voicing {
                Canvas { context, size in
                    draw(voicing: voicing, in: context, size: size)
                }
                .aspectRatio(0.78, contentMode: .fit)
            } else {
                // A chord with no catalogued shape still has a name worth
                // showing; an empty box would read as a rendering failure.
                Text("—")
                    .foregroundStyle(Theme.inkFaint)
                    .aspectRatio(0.78, contentMode: .fit)
            }
        }
    }

    private func draw(voicing: Voicing, in context: GraphicsContext, size: CGSize) {
        let stringCount = 6
        let markerRow: CGFloat = 14
        let baseFret = voicing.baseFret

        let gridTop = markerRow
        let gridHeight = size.height - markerRow
        let gridWidth = size.width * 0.82
        let gridLeft = (size.width - gridWidth) / 2

        let stringSpacing = gridWidth / CGFloat(stringCount - 1)
        let fretSpacing = gridHeight / CGFloat(visibleFrets)

        func x(forString index: Int) -> CGFloat {
            gridLeft + CGFloat(index) * stringSpacing
        }
        func y(forFret fret: Int) -> CGFloat {
            gridTop + CGFloat(fret) * fretSpacing
        }

        let lineColour = Theme.ink.opacity(0.35)

        // Nut: a thick bar, but only when the shape sits at the top of the neck.
        if baseFret == 1 {
            var nut = Path()
            nut.move(to: CGPoint(x: gridLeft, y: gridTop))
            nut.addLine(to: CGPoint(x: gridLeft + gridWidth, y: gridTop))
            context.stroke(nut, with: .color(Theme.ink.opacity(0.75)), lineWidth: 3.5)
        } else {
            context.draw(
                Text("\(baseFret)")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.inkTertiary),
                at: CGPoint(x: gridLeft - 10, y: gridTop + fretSpacing / 2)
            )
        }

        for fret in (baseFret == 1 ? 1 : 0)...visibleFrets {
            var line = Path()
            line.move(to: CGPoint(x: gridLeft, y: y(forFret: fret)))
            line.addLine(to: CGPoint(x: gridLeft + gridWidth, y: y(forFret: fret)))
            context.stroke(line, with: .color(lineColour), lineWidth: 1)
        }

        for index in 0..<stringCount {
            var line = Path()
            line.move(to: CGPoint(x: x(forString: index), y: gridTop))
            line.addLine(to: CGPoint(x: x(forString: index), y: gridTop + gridHeight))
            context.stroke(line, with: .color(lineColour), lineWidth: 1)
        }

        // Barre first, so finger dots sit on top of it.
        if let barre = voicing.barre, barre.fret >= baseFret,
           barre.fret < baseFret + visibleFrets {
            let row = barre.fret - baseFret
            let centreY = y(forFret: row) + fretSpacing / 2
            let start = x(forString: barre.fromString)
            let end = x(forString: barre.toString)
            let capsule = Path(
                roundedRect: CGRect(
                    x: min(start, end) - 6,
                    y: centreY - 7,
                    width: abs(end - start) + 12,
                    height: 14
                ),
                cornerRadius: 7
            )
            context.fill(capsule, with: .color(Theme.ink))
        }

        for (index, fret) in voicing.frets.enumerated() {
            let stringX = x(forString: index)

            guard let fret else {
                // Muted: a cross above the nut.
                let size: CGFloat = 4
                var cross = Path()
                cross.move(to: CGPoint(x: stringX - size, y: markerRow / 2 - size))
                cross.addLine(to: CGPoint(x: stringX + size, y: markerRow / 2 + size))
                cross.move(to: CGPoint(x: stringX + size, y: markerRow / 2 - size))
                cross.addLine(to: CGPoint(x: stringX - size, y: markerRow / 2 + size))
                context.stroke(cross, with: .color(Theme.inkTertiary), lineWidth: 1.5)
                continue
            }

            if fret == 0 {
                // Open: a ring above the nut.
                let radius: CGFloat = 4
                let ring = Path(
                    ellipseIn: CGRect(
                        x: stringX - radius,
                        y: markerRow / 2 - radius,
                        width: radius * 2,
                        height: radius * 2
                    )
                )
                context.stroke(ring, with: .color(Theme.inkTertiary), lineWidth: 1.5)
                continue
            }

            let row = fret - baseFret
            guard row >= 0, row < visibleFrets else { continue }
            let centreY = y(forFret: row) + fretSpacing / 2
            let radius = min(stringSpacing, fretSpacing) * 0.34
            let dot = Path(
                ellipseIn: CGRect(
                    x: stringX - radius,
                    y: centreY - radius,
                    width: radius * 2,
                    height: radius * 2
                )
            )
            context.fill(dot, with: .color(Theme.ink))
        }
    }
}

#Preview {
    HStack(spacing: 24) {
        ForEach(["C", "Am", "F", "D/F#"], id: \.self) { symbol in
            let chord = Chord(symbol: symbol)!
            ChordDiagramView(chord: chord, voicing: ChordLibrary.preferredVoicing(for: chord))
                .frame(width: 90)
        }
    }
    .padding()
}
