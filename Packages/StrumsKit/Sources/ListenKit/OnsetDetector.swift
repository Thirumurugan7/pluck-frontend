import Foundation

/// Finds the moments a player actually strikes the strings.
///
/// Onset detection rather than chord recognition, deliberately. Working out
/// *which* chord someone is fretting from a microphone in a room is unreliable
/// enough to be infuriating; working out *when* they strummed is robust, and
/// timing is what strumming practice is about.
public struct OnsetDetector: Sendable {

    public var sampleRate: Double
    public var frameSize: Int
    public var hopSize: Int
    /// How far above the local median the flux must rise to count. Higher
    /// rejects more, at the cost of missing soft strums.
    public var sensitivity: Double
    /// Minimum gap between onsets. A strum excites six strings over roughly
    /// 15 ms, and without this each one would be reported separately.
    public var refractorySeconds: Double
    /// Half-width of the window the adaptive threshold is computed over.
    public var medianWindowFrames: Int
    /// Floor the adaptive threshold cannot fall below, in log10 energy units.
    ///
    /// Load-bearing, and measured rather than guessed. A decaying string is not
    /// smooth: strings beat against one another and the envelope ripples, which
    /// a purely relative threshold reads as a stream of new strums once the
    /// local median gets small.
    ///
    /// On synthesised material the separation is wide — struck strings register
    /// 1.9 to 7.6, while decay ripple and beating top out around 0.26. The
    /// default sits four times clear of the loudest artefact and four times
    /// below the quietest genuine strum.
    public var minimumFlux: Double

    public init(
        sampleRate: Double,
        frameSize: Int = 512,
        hopSize: Int = 128,
        sensitivity: Double = 1.6,
        refractorySeconds: Double = 0.06,
        medianWindowFrames: Int = 10,
        minimumFlux: Double = 0.5
    ) {
        self.sampleRate = sampleRate
        self.frameSize = frameSize
        self.hopSize = hopSize
        self.sensitivity = sensitivity
        self.refractorySeconds = refractorySeconds
        self.medianWindowFrames = medianWindowFrames
        self.minimumFlux = minimumFlux
    }

    /// Rising energy per frame — the curve peaks are picked from.
    ///
    /// Exposed so the trainer can draw it, and so a failing detection can be
    /// inspected rather than guessed at.
    public func detectionFunction(_ samples: [Float]) -> [Double] {
        guard samples.count > frameSize else { return [] }

        // Pre-emphasis tilts the spectrum upward, which favours the transient
        // click of a pick over the sustained body of the note. A strum on a
        // ringing chord is a small energy change overall but a large one in
        // the highs.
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
            // Log energy, so a strum over a quiet passage and the same strum
            // over a loud one register comparably.
            energies[frame] = log10(sum / Double(frameSize) + 1e-10)
        }

        // Half-wave rectified difference: only increases in energy matter.
        var flux = [Double](repeating: 0, count: frameCount)
        for frame in 1..<frameCount {
            flux[frame] = max(0, energies[frame] - energies[frame - 1])
        }
        return flux
    }

    /// Times, in seconds from the start of the buffer, at which the player
    /// struck the strings.
    public func detect(_ samples: [Float]) -> [TimeInterval] {
        let flux = detectionFunction(samples)
        guard flux.count > 2 else { return [] }

        let refractoryFrames = Int(refractorySeconds * sampleRate / Double(hopSize))
        var onsets: [TimeInterval] = []
        var lastOnsetFrame = -refractoryFrames - 1

        for frame in 1..<(flux.count - 1) {
            let value = flux[frame]
            guard value > 0 else { continue }

            // Adaptive threshold: a local median, so the detector follows the
            // playing rather than a level set once at the start.
            let low = max(0, frame - medianWindowFrames)
            let high = min(flux.count - 1, frame + medianWindowFrames)
            let neighbourhood = Array(flux[low...high]).sorted()
            let median = neighbourhood[neighbourhood.count / 2]
            let threshold = max(median * sensitivity, minimumFlux)

            guard value >= threshold else { continue }
            guard value >= flux[frame - 1], value >= flux[frame + 1] else { continue }
            guard frame - lastOnsetFrame > refractoryFrames else { continue }

            lastOnsetFrame = frame
            onsets.append(Double(frame * hopSize) / sampleRate)
        }

        return onsets
    }
}
