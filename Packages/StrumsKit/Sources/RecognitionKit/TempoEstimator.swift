import Foundation

/// Finds the pulse: how fast, and where the beats fall.
///
/// Everything downstream is beat-synchronous — chords are decided per beat and
/// written into bars — so getting this wrong does not degrade the result, it
/// invalidates it.
public struct TempoEstimator {

    public struct Result: Sendable {
        public let bpm: Double
        /// Beat positions in seconds, across the whole recording.
        public let beats: [TimeInterval]
    }

    public var sampleRate: Double
    public var hopSize: Int
    public var minBPM: Double
    public var maxBPM: Double

    public init(
        sampleRate: Double,
        hopSize: Int = 512,
        minBPM: Double = 60,
        maxBPM: Double = 180
    ) {
        self.sampleRate = sampleRate
        self.hopSize = hopSize
        self.minBPM = minBPM
        self.maxBPM = maxBPM
    }

    /// Rising spectral energy per frame — the curve the pulse is found in.
    func onsetEnvelope(_ samples: [Float]) -> [Double] {
        let frameSize = hopSize * 2
        guard samples.count > frameSize else { return [] }

        var emphasised = [Double](repeating: 0, count: samples.count)
        for index in 1..<samples.count {
            emphasised[index] = Double(samples[index]) - 0.97 * Double(samples[index - 1])
        }

        let frameCount = (samples.count - frameSize) / hopSize + 1
        var energies = [Double](repeating: 0, count: frameCount)
        for frame in 0..<frameCount {
            let start = frame * hopSize
            var sum = 0.0
            for index in start..<(start + frameSize) {
                sum += emphasised[index] * emphasised[index]
            }
            energies[frame] = log10(sum / Double(frameSize) + 1e-10)
        }

        var flux = [Double](repeating: 0, count: frameCount)
        for frame in 1..<frameCount {
            flux[frame] = max(0, energies[frame] - energies[frame - 1])
        }
        return flux
    }

    public func estimate(_ samples: [Float]) -> Result? {
        let envelope = onsetEnvelope(samples)
        guard envelope.count > 16 else { return nil }

        let framesPerSecond = sampleRate / Double(hopSize)
        let minLag = max(1, Int(60.0 / maxBPM * framesPerSecond))
        let maxLag = min(envelope.count / 2, Int(60.0 / minBPM * framesPerSecond))
        guard maxLag > minLag else { return nil }

        // Autocorrelate the onset envelope: a steady pulse shows up as a peak
        // at the beat period.
        var bestLag = minLag
        var bestScore = -Double.infinity
        for lag in minLag...maxLag {
            var score = 0.0
            for index in 0..<(envelope.count - lag) {
                score += envelope[index] * envelope[index + lag]
            }
            score /= Double(envelope.count - lag)

            // Without this, a lag of two or three beats correlates just as
            // well and the tempo comes out halved.
            let bpm = 60.0 * framesPerSecond / Double(lag)
            let preference = exp(-pow(log(bpm / 110) / 0.9, 2) / 2)
            score *= preference

            if score > bestScore {
                bestScore = score
                bestLag = lag
            }
        }

        let period = Double(bestLag)
        let bpm = 60.0 * framesPerSecond / period

        // Phase: slide a pulse train across the envelope and keep the offset
        // that collects the most onset energy.
        var bestOffset = 0
        var bestPhaseScore = -Double.infinity
        for offset in 0..<bestLag {
            var score = 0.0
            var position = Double(offset)
            while position < Double(envelope.count) {
                let index = Int(position.rounded())
                if index < envelope.count { score += envelope[index] }
                position += period
            }
            if score > bestPhaseScore {
                bestPhaseScore = score
                bestOffset = offset
            }
        }

        var beats: [TimeInterval] = []
        var position = Double(bestOffset)
        while position < Double(envelope.count) {
            beats.append(position / framesPerSecond)
            position += period
        }

        // Extend backwards to the start of the recording.
        //
        // The flux of the very first frame is unmeasurable — there is no frame
        // before it to compare against — so an attack right at the top of the
        // file is invisible to the phase search, and the grid starts a whole
        // beat late. Every bar boundary after that is then off by one beat,
        // which straddles the chord changes rather than landing on them.
        // `period` is measured in frames; beats are in seconds.
        let periodSeconds = period / framesPerSecond
        if var earliest = beats.first {
            while earliest - periodSeconds > -periodSeconds * 0.25 {
                earliest -= periodSeconds
                beats.insert(max(0, earliest), at: 0)
            }
        }

        guard beats.count >= 2 else { return nil }
        return Result(bpm: bpm, beats: beats)
    }
}
