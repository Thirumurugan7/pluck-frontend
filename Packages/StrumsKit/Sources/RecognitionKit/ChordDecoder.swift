import ChordKit
import Foundation

/// Decides which chord each beat is playing.
public struct ChordDecoder {

    /// Qualities the decoder can tell apart.
    ///
    /// Kept small on purpose. Extensions and inversions are barely
    /// distinguishable from their parent triads in chroma, so offering them
    /// buys wrong answers rather than detail.
    /// Triads only. A seventh template shares three of its four notes with a
    /// triad a third away, so offering both makes every major chord a
    /// candidate relative minor seventh — which is precisely the mistake the
    /// first version of this made on every G in the test progression.
    public static let qualities: [ChordQuality] = [.major, .minor]

    /// How strongly the decoder prefers to stay on the chord it is already on.
    ///
    /// Real chords last bars; a frame-by-frame best guess flickers between
    /// relative majors and minors, which share two of three notes. This is a
    /// cheap stand-in for a transition model and does most of its work.
    public var stickiness: Double
    /// How much a matching bass note counts toward a chord's root.
    ///
    /// Two chords a third apart share two of three notes; what separates them
    /// in practice is which note is underneath. Without this the decoder has
    /// no way to prefer C major over A minor beyond whichever harmonic
    /// happened to be louder.
    public var bassWeight: Double
    /// Added when a chord's root is the loudest note in the bass.
    public var rootBonus: Double
    /// Below this, a beat is called ambiguous rather than guessed at.
    public var minimumConfidence: Double

    public init(
        stickiness: Double = 0.08,
        bassWeight: Double = 0.25,
        rootBonus: Double = 0.0,
        minimumConfidence: Double = 0.0
    ) {
        self.stickiness = stickiness
        self.bassWeight = bassWeight
        self.rootBonus = rootBonus
        self.minimumConfidence = minimumConfidence
    }

    /// Unit-length templates for every candidate chord.
    static let templates: [(chord: Chord, vector: [Double])] = {
        var result: [(Chord, [Double])] = []
        for root in 0..<12 {
            for quality in qualities {
                let chord = Chord(root: PitchClass(root), quality: quality)
                var vector = [Double](repeating: 0, count: 12)
                for interval in quality.intervals {
                    vector[((root + interval) % 12 + 12) % 12] = 1
                }
                let norm = vector.reduce(0) { $0 + $1 * $1 }.squareRoot()
                if norm > 0 {
                    result.append((chord, vector.map { $0 / norm }))
                }
            }
        }
        return result
    }()

    private func similarity(_ chroma: [Double], _ template: [Double]) -> Double {
        let norm = chroma.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard norm > 0 else { return 0 }
        var dot = 0.0
        for index in 0..<12 { dot += chroma[index] * template[index] }
        return dot / norm
    }

    /// Averages chroma frames within each beat.
    ///
    /// Chords change on beats, so deciding per beat rather than per frame both
    /// removes most of the noise and produces something that can be written
    /// into bars directly.
    public func beatChroma(
        frames: [[Double]],
        frameTimes: [TimeInterval],
        beats: [TimeInterval]
    ) -> [[Double]] {
        guard !frames.isEmpty, beats.count >= 2 else { return [] }
        var result: [[Double]] = []

        for index in 0..<(beats.count - 1) {
            let start = beats[index]
            let end = beats[index + 1]
            var accumulated = [Double](repeating: 0, count: 12)
            var count = 0

            for (frameIndex, time) in frameTimes.enumerated() where time >= start && time < end {
                for bin in 0..<12 { accumulated[bin] += frames[frameIndex][bin] }
                count += 1
            }
            if count > 0 {
                for bin in 0..<12 { accumulated[bin] /= Double(count) }
            }
            result.append(accumulated)
        }
        return result
    }

    public struct BeatChord: Sendable {
        public let chord: Chord
        public let confidence: Double
    }

    /// One chord per beat.
    ///
    /// `beatBass` is optional so the decoder can still be exercised on chroma
    /// alone, but supplying it is what separates a chord from its relative.
    public func decode(beatChroma: [[Double]], beatBass: [[Double]] = []) -> [BeatChord] {
        var result: [BeatChord] = []
        var previous: Chord?

        for (index, chroma) in beatChroma.enumerated() {
            let bass = index < beatBass.count ? beatBass[index] : nil
            var bestChord = Chord(root: .c, quality: .major)
            var bestScore = -Double.infinity

            for (chord, template) in Self.templates {
                var score = similarity(chroma, template)
                if let bass {
                    score += bassWeight * bass[chord.root.value]
                    // A discrete bonus on top of the proportional one. Chords a
                    // third apart share two of three notes, and the loudest
                    // bass note is the evidence that settles them — without
                    // this, a IV chord is read as its relative minor for a
                    // whole song.
                    if let strongest = bass.enumerated().max(by: { $0.element < $1.element })?.offset,
                       strongest == chord.root.value {
                        score += rootBonus
                    }
                }
                if let previous, chord == previous { score += stickiness }
                if score > bestScore {
                    bestScore = score
                    bestChord = chord
                }
            }

            previous = bestChord
            result.append(BeatChord(chord: bestChord, confidence: bestScore))
        }
        return smoothed(result)
    }

    /// Removes chords that last a single beat between two identical neighbours.
    ///
    /// Music almost never does that; a decoder does it constantly, on one weak
    /// beat where a passing note tips the balance. Beyond looking wrong, a
    /// one-beat blip creates two spurious chord changes, and the meter is
    /// worked out from where changes fall — a single stray beat was enough to
    /// have a song in four charted in two.
    ///
    /// Preferred to leaning harder on stickiness, which suppresses the same
    /// flicker but also cements genuine mistakes for bars at a time.
    private func smoothed(_ beats: [BeatChord]) -> [BeatChord] {
        guard beats.count > 2 else { return beats }
        var result = beats
        for index in 1..<(beats.count - 1) {
            let before = result[index - 1].chord
            let after = beats[index + 1].chord
            if before == after, result[index].chord != before {
                result[index] = BeatChord(chord: before, confidence: result[index].confidence)
            }
        }
        return result
    }
}
