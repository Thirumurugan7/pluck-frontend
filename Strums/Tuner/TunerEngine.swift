import AVFoundation
import ListenKit
import Observation
import SwiftUI

/// Listens to the microphone and reports what note is sounding.
///
/// The detector runs on the audio thread's buffers and only the finished
/// reading crosses to the main actor — pitch detection is far too much work to
/// do on the main thread sixty times a second, and far too little to be worth
/// a queue.
@MainActor
@Observable
final class TunerEngine {

    enum Status: Equatable {
        case idle
        case listening
        case denied
        case failed(String)
    }

    private(set) var status: Status = .idle
    /// Latest smoothed reading, or nil when nothing is being played.
    private(set) var reading: TunerReading?
    /// Input loudness, 0 to 1, for the level meter.
    private(set) var level: Double = 0

    private let engine = AVAudioEngine()
    private let tuner = Tuner()
    private var smoother = ReadingSmoother(capacity: 7)
    private var isTapped = false
    /// Frames of quiet before the display gives up on the last note, so it
    /// does not blank out between plucks.
    private var quietFrames = 0

    var isListening: Bool { status == .listening }

    func start() {
        guard status != .listening else { return }

        AVAudioApplication.requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                guard granted else {
                    self.status = .denied
                    return
                }
                self.beginListening()
            }
        }
    }

    private func beginListening() {
        let session = AVAudioSession.sharedInstance()
        do {
            // .measurement turns off the processing that would otherwise
            // reshape the signal — a tuner wants the guitar as it is, not as
            // a voice call would like it.
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
            try session.setActive(true)
        } catch {
            status = .failed("Could not open the microphone: \(error.localizedDescription)")
            return
        }

        // Checked before touching inputNode: on a machine with no capture
        // device, reaching for the node at all is enough to bring the app down.
        guard session.isInputAvailable else {
            status = .failed("No microphone is available on this device.")
            return
        }

        let input = engine.inputNode
        // Read the format only after the session is active. Activation can
        // change the sample rate, and a tap installed with the earlier format
        // aborts the process rather than returning an error.
        let format = input.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            status = .failed("The microphone reported no usable input format.")
            return
        }

        if isTapped {
            input.removeTap(onBus: 0)
            isTapped = false
        }

        // Typed @Sendable deliberately. This class is @MainActor, and a plain
        // closure written inside it inherits that isolation — which the audio
        // engine then calls on the realtime render thread, tripping the
        // isolation assertion and killing the process. A @Sendable closure does
        // not inherit isolation, so the analysis runs where it is handed to us
        // and only the finished reading hops to the main actor.
        let tap: @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void = { [weak self] buffer, _ in
            guard let (detected, level) = Self.analyse(buffer) else { return }
            Task { @MainActor in
                self?.consume(detected, level: level)
            }
        }

        // A nil format tells the engine to use the node's own, so the two can
        // never disagree.
        input.installTap(onBus: 0, bufferSize: 4_096, format: nil, block: tap)
        isTapped = true

        engine.prepare()
        do {
            try engine.start()
            status = .listening
        } catch {
            input.removeTap(onBus: 0)
            isTapped = false
            status = .failed("Could not start listening: \(error.localizedDescription)")
        }
    }

    /// Runs on the audio render thread, so it touches no shared state.
    ///
    /// The detector is built per buffer from that buffer's own sample rate: a
    /// route change mid-session would otherwise leave it measuring against a
    /// stale rate and confidently reporting the wrong note.
    private nonisolated static func analyse(
        _ buffer: AVAudioPCMBuffer
    ) -> (PitchDetector.Result?, Double)? {
        guard
            buffer.frameLength > 0,
            let channel = buffer.floatChannelData?[0]
        else { return nil }

        let rate = buffer.format.sampleRate
        guard rate > 0 else { return nil }

        let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        var sum = 0.0
        for sample in samples { sum += Double(sample) * Double(sample) }
        let rms = (sum / Double(max(1, samples.count))).squareRoot()

        return (PitchDetector(sampleRate: rate).detect(samples), rms)
    }

    private func consume(_ result: PitchDetector.Result?, level rms: Double) {
        // Map to a meter reading with some headroom; guitar into a phone mic
        // rarely exceeds a quarter of full scale.
        level = min(1, rms * 8)

        guard let result, result.confidence > 0.82 else {
            quietFrames += 1
            // Roughly a second of nothing before the note clears.
            if quietFrames > 12 {
                reading = nil
                smoother.reset()
            }
            return
        }

        quietFrames = 0
        let smoothed = smoother.add(result.frequency)
        reading = tuner.reading(for: smoothed, confidence: result.confidence)
    }

    func stop() {
        if isTapped {
            engine.inputNode.removeTap(onBus: 0)
            isTapped = false
        }
        engine.stop()
        smoother.reset()
        reading = nil
        level = 0
        status = .idle
    }
}
