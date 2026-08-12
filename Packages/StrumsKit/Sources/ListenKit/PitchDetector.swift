import Foundation

/// Estimates the fundamental frequency of a buffer using YIN.
///
/// Chosen over plain autocorrelation because a guitar's second harmonic is
/// often stronger than its fundamental, and autocorrelation happily locks onto
/// it — a tuner that reads the low E an octave high is worse than no tuner.
/// YIN's cumulative mean normalisation is specifically what suppresses that
/// octave error.
public struct PitchDetector: Sendable {

    public struct Result: Sendable, Hashable {
        public let frequency: Double
        /// 0 to 1. Below about 0.8 the reading is usually noise or silence.
        public let confidence: Double
    }

    public var sampleRate: Double
    /// Below this, a dip in the difference function counts as periodic.
    /// Lower is stricter and rejects more borderline readings.
    public var threshold: Double
    public var minFrequency: Double
    public var maxFrequency: Double
    /// Buffers quieter than this are treated as silence rather than analysed.
    public var silenceThreshold: Float

    public init(
        sampleRate: Double,
        threshold: Double = 0.15,
        minFrequency: Double = 60,
        maxFrequency: Double = 1_400,
        silenceThreshold: Float = 0.005
    ) {
        self.sampleRate = sampleRate
        self.threshold = threshold
        self.minFrequency = minFrequency
        self.maxFrequency = maxFrequency
        self.silenceThreshold = silenceThreshold
    }

    public func detect(_ samples: [Float]) -> Result? {
        guard samples.count >= 256 else { return nil }

        // Silence check first: running YIN over near-silence produces
        // confident-looking nonsense.
        var energy = 0.0
        for sample in samples { energy += Double(sample) * Double(sample) }
        let rms = (energy / Double(samples.count)).squareRoot()
        guard rms > Double(silenceThreshold) else { return nil }

        let maxTau = min(samples.count / 2, Int(sampleRate / minFrequency))
        let minTau = max(2, Int(sampleRate / maxFrequency))
        guard maxTau > minTau + 2 else { return nil }

        let window = samples.count - maxTau
        guard window > 0 else { return nil }

        // Squared difference between the signal and itself delayed by tau.
        var difference = [Double](repeating: 0, count: maxTau)
        for tau in 1..<maxTau {
            var sum = 0.0
            for index in 0..<window {
                let delta = Double(samples[index]) - Double(samples[index + tau])
                sum += delta * delta
            }
            difference[tau] = sum
        }

        // Cumulative mean normalisation. This is what stops the detector
        // reporting a subharmonic: without it, tau = 0 always looks best.
        var normalised = [Double](repeating: 1, count: maxTau)
        var runningSum = 0.0
        for tau in 1..<maxTau {
            runningSum += difference[tau]
            normalised[tau] = runningSum > 0
                ? difference[tau] * Double(tau) / runningSum
                : 1
        }

        // First dip below the threshold, descending to its local minimum.
        var bestTau = -1
        var tau = minTau
        while tau < maxTau {
            if normalised[tau] < threshold {
                while tau + 1 < maxTau, normalised[tau + 1] < normalised[tau] {
                    tau += 1
                }
                bestTau = tau
                break
            }
            tau += 1
        }

        // Nothing crossed the threshold: fall back to the shallowest dip, and
        // let the confidence say how weak it was.
        if bestTau < 0 {
            var minimumValue = Double.infinity
            for candidate in minTau..<maxTau where normalised[candidate] < minimumValue {
                minimumValue = normalised[candidate]
                bestTau = candidate
            }
            guard bestTau > 0 else { return nil }
        }

        let refined = parabolicMinimum(normalised, around: bestTau)
        guard refined > 0 else { return nil }

        let frequency = sampleRate / refined
        guard frequency >= minFrequency, frequency <= maxFrequency else { return nil }

        return Result(
            frequency: frequency,
            confidence: max(0, min(1, 1 - normalised[bestTau]))
        )
    }

    /// Fits a parabola through the minimum and its neighbours, so the period
    /// is not quantised to whole samples. At the high end of the range a whole
    /// sample is worth tens of cents, which a tuner cannot afford.
    private func parabolicMinimum(_ values: [Double], around index: Int) -> Double {
        guard index > 0, index + 1 < values.count else { return Double(index) }
        let previous = values[index - 1]
        let current = values[index]
        let next = values[index + 1]
        let denominator = 2 * (2 * current - next - previous)
        guard denominator != 0 else { return Double(index) }
        return Double(index) + (next - previous) / denominator
    }
}
