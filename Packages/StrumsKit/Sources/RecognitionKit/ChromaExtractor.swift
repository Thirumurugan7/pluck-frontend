import Foundation

/// Energy per pitch class, frame by frame.
///
/// Chroma throws away octave, which is exactly what chord recognition wants:
/// a C major chord is the same chord whether the bass plays C2 or C4, and
/// keeping the octave would make every voicing look like a different chord.
public struct ChromaExtractor {

    public var sampleRate: Double
    public var frameSize: Int
    public var hopSize: Int
    /// Low enough to include a bass guitar's open E at 41 Hz.
    ///
    /// This was 70 Hz, which sounds cautious and is in fact a bug: it excluded
    /// the fundamental of most bass notes outright, so the "bass" chroma was
    /// reading harmonics rather than the note being played, and could not do
    /// the one job it exists for.
    public var minFrequency: Double
    /// Above this there is little chord information and plenty of cymbals.
    public var maxFrequency: Double

    /// - Note on `frameSize`: it has to be this long. Bin spacing is
    ///   `sampleRate / frameSize`, and a semitone near the guitar's low
    ///   register spans only about 6 Hz. At 4096 the bins are 10.8 Hz apart —
    ///   wider than the notes they are meant to tell apart — and the chroma
    ///   comes out nearly flat, which reads downstream as a confident wrong
    ///   chord rather than as missing information. At 16384 the bins are 2.7 Hz
    ///   and the register resolves.
    public init(
        sampleRate: Double,
        frameSize: Int = 16_384,
        hopSize: Int = 4_096,
        minFrequency: Double = 70,
        maxFrequency: Double = 2_000
    ) {
        self.sampleRate = sampleRate
        self.frameSize = frameSize
        self.hopSize = hopSize
        self.minFrequency = minFrequency
        self.maxFrequency = maxFrequency
    }

    public struct Result: Sendable {
        /// Full-range chroma: what notes are sounding.
        public let frames: [[Double]]
        /// Chroma of the low register only.
        ///
        /// Kept separate because the bass note is the single strongest clue to
        /// a chord's root, and folding it into one vector throws that away —
        /// C major and A minor share two notes and are told apart mostly by
        /// which one is underneath.
        public let bassFrames: [[Double]]
        public let times: [TimeInterval]
    }

    /// One 12-element vector per frame, each normalised so loud and quiet
    /// passages compare on equal terms.
    public func chroma(of samples: [Float]) -> Result {
        guard samples.count >= frameSize, let fft = FFTProcessor(size: frameSize) else {
            return Result(frames: [], bassFrames: [], times: [])
        }

        let half = frameSize / 2

        // Candidate fundamentals across the guitar's range, each with the bins
        // its first few harmonics land in.
        //
        // Chroma built by letting every spectral peak vote for its own pitch
        // class attributes harmonics to the wrong note: the third harmonic of
        // an E is a B, so an E in the chord votes for B as loudly as for
        // itself. Scoring fundamentals instead makes harmonics reinforce the
        // note that produced them.
        let harmonicWeights = [1.0, 0.55, 0.35, 0.22]
        var noteBins: [(pitchClass: Int, bins: [(index: Int, weight: Double)])] = []
        var bassNotes: [(pitchClass: Int, bins: [(index: Int, weight: Double)])] = []

        for midi in 40...76 {
            let fundamental = 440 * pow(2.0, (Double(midi) - 69) / 12)
            guard fundamental >= minFrequency else { continue }

            var bins: [(Int, Double)] = []
            for (harmonic, weight) in harmonicWeights.enumerated() {
                let frequency = fundamental * Double(harmonic + 1)
                guard frequency <= maxFrequency, frequency < sampleRate / 2 else { break }
                let index = Int((frequency * Double(frameSize) / sampleRate).rounded())
                guard index > 0, index < half - 1 else { continue }
                bins.append((index, weight))
            }
            guard !bins.isEmpty else { continue }
            noteBins.append((((midi % 12) + 12) % 12, bins))
            // A1 to G3. The low bound stops short of a kick drum's thump,
            // which is broadband, lands on no pitch class in particular, and
            // on a full mix is louder than the bass guitar it would drown.
            if midi <= 55 {
                bassNotes.append((((midi % 12) + 12) % 12, Array(bins.prefix(2))))
            }
        }

        var frames: [[Double]] = []
        var bassFrames: [[Double]] = []
        var times: [TimeInterval] = []
        var start = 0

        while start + frameSize <= samples.count {
            let magnitudes = fft.magnitudes(of: samples[start..<(start + frameSize)])
            var vector = [Double](repeating: 0, count: 12)

            for note in noteBins {
                var salience = 0.0
                for (index, weight) in note.bins {
                    // Take the strongest of three neighbouring bins: a real
                    // instrument is never exactly in tune, and insisting on the
                    // nominal bin throws away notes that are a few cents off.
                    let peak = max(magnitudes[index - 1], max(magnitudes[index], magnitudes[index + 1]))
                    // Log compression: without it a single loud fundamental
                    // buries the rest of the chord.
                    salience += log1p(Double(peak) * 40) * weight
                }
                vector[note.pitchClass] += salience
            }

            var bass = [Double](repeating: 0, count: 12)
            for note in bassNotes {
                var salience = 0.0
                for (index, weight) in note.bins {
                    let peak = max(magnitudes[index - 1], max(magnitudes[index], magnitudes[index + 1]))
                    salience += log1p(Double(peak) * 40) * weight
                }
                bass[note.pitchClass] += salience
            }

            let total = vector.reduce(0, +)
            if total > 0 {
                for index in vector.indices { vector[index] /= total }
            }
            let bassTotal = bass.reduce(0, +)
            if bassTotal > 0 {
                for index in bass.indices { bass[index] /= bassTotal }
            }

            frames.append(vector)
            bassFrames.append(bass)
            times.append(Double(start) / sampleRate)
            start += hopSize
        }

        return Result(frames: frames, bassFrames: bassFrames, times: times)
    }
}
