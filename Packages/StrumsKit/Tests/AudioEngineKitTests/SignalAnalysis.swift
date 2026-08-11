import Foundation

/// Test-only signal analysis.
///
/// Kept here rather than in ListenKit so that the synthesiser's tests do not
/// depend on the detector's correctness — a bug shared between them would
/// otherwise cancel out and both suites would pass.
enum SignalAnalysis {

    /// Estimates the fundamental by autocorrelation, with parabolic
    /// interpolation around the peak for sub-sample resolution.
    static func estimateFrequency(
        _ samples: [Float],
        sampleRate: Double,
        minHz: Double = 60,
        maxHz: Double = 1_400
    ) -> Double? {
        let minLag = max(2, Int(sampleRate / maxHz))
        let maxLag = min(samples.count / 2 - 1, Int(sampleRate / minHz))
        guard maxLag > minLag else { return nil }

        func correlation(atLag lag: Int) -> Double {
            var sum = 0.0
            let limit = samples.count - lag
            for index in 0..<limit {
                sum += Double(samples[index]) * Double(samples[index + lag])
            }
            return sum / Double(limit)
        }

        var bestLag = minLag
        var bestValue = -Double.infinity
        for lag in minLag...maxLag {
            let value = correlation(atLag: lag)
            if value > bestValue {
                bestValue = value
                bestLag = lag
            }
        }
        guard bestValue > 0, bestLag > minLag, bestLag < maxLag else { return nil }

        // Refine using the two neighbouring lags.
        let previous = correlation(atLag: bestLag - 1)
        let next = correlation(atLag: bestLag + 1)
        let denominator = previous - 2 * bestValue + next
        let shift = denominator == 0 ? 0 : 0.5 * (previous - next) / denominator
        return sampleRate / (Double(bestLag) + shift)
    }

    /// Interval between two frequencies in cents. 100 cents is one semitone.
    static func cents(_ measured: Double, _ reference: Double) -> Double {
        1_200 * log2(measured / reference)
    }

    static func rms(_ samples: ArraySlice<Float>) -> Double {
        guard !samples.isEmpty else { return 0 }
        let sum = samples.reduce(0.0) { $0 + Double($1) * Double($1) }
        return (sum / Double(samples.count)).squareRoot()
    }

    /// RMS of the window starting at `time`, useful for asserting that a strum
    /// actually produced sound where the timeline said it would.
    static func rms(
        _ samples: [Float],
        atTime time: Double,
        windowSeconds: Double,
        sampleRate: Double
    ) -> Double {
        let start = max(0, Int(time * sampleRate))
        let end = min(samples.count, start + Int(windowSeconds * sampleRate))
        guard start < end else { return 0 }
        return rms(samples[start..<end])
    }

    static func peak(_ samples: [Float]) -> Float {
        samples.reduce(0) { max($0, abs($1)) }
    }

    static func allFinite(_ samples: [Float]) -> Bool {
        samples.allSatisfy { $0.isFinite }
    }
}
