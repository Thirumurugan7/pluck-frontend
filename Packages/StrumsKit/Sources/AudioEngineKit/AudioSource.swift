import AVFoundation
import Foundation
import SongKit

/// Where the audio under a chart comes from.
///
/// The player, the chart, the scorer and the editor all work the same way
/// whatever is behind this: they read the timeline for structure and ask the
/// source for samples. Swapping a synthesised backing for a real recording
/// changes nothing downstream.
public protocol AudioSource: Sendable {
    /// Mono samples at the requested rate.
    func loadSamples(sampleRate: Double) throws -> [Float]
}

/// Audio generated from the chart itself.
public struct SynthesisedAudioSource: AudioSource {
    public let timeline: Timeline
    public let options: TimelineRenderer.Options

    public init(timeline: Timeline, options: TimelineRenderer.Options = .default) {
        self.timeline = timeline
        self.options = options
    }

    public func loadSamples(sampleRate: Double) throws -> [Float] {
        var options = options
        options.synth.sampleRate = sampleRate
        return TimelineRenderer.render(timeline, options: options)
    }
}

/// A recording the user already has.
///
/// Read straight off disk and mixed to mono at the engine's rate. Nothing is
/// copied anywhere, stored, or uploaded — the file stays where the user put it.
public struct FileAudioSource: AudioSource {
    public let url: URL

    public enum LoadError: Error, LocalizedError {
        case unreadable(String)
        case empty

        public var errorDescription: String? {
            switch self {
            case let .unreadable(reason): "That file could not be read: \(reason)"
            case .empty: "That file contains no audio."
            }
        }
    }

    public init(url: URL) {
        self.url = url
    }

    public func loadSamples(sampleRate: Double) throws -> [Float] {
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw LoadError.unreadable(error.localizedDescription)
        }

        guard file.length > 0 else { throw LoadError.empty }

        let sourceFormat = file.processingFormat
        guard
            let targetFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: sampleRate,
                channels: 1,
                interleaved: false
            )
        else {
            throw LoadError.unreadable("unsupported output format")
        }

        // Read the whole file first, then convert in one pass. Songs are a few
        // minutes at most, and holding the samples is what lets the chart seek
        // instantly rather than waiting on disk.
        guard
            let inputBuffer = AVAudioPCMBuffer(
                pcmFormat: sourceFormat,
                frameCapacity: AVAudioFrameCount(file.length)
            )
        else {
            throw LoadError.unreadable("could not allocate a read buffer")
        }

        do {
            try file.read(into: inputBuffer)
        } catch {
            throw LoadError.unreadable(error.localizedDescription)
        }

        // Already mono at the right rate: take it directly.
        if sourceFormat.sampleRate == sampleRate, sourceFormat.channelCount == 1,
           let channel = inputBuffer.floatChannelData?[0] {
            return Array(UnsafeBufferPointer(start: channel, count: Int(inputBuffer.frameLength)))
        }

        guard let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
            throw LoadError.unreadable("no conversion path from this format")
        }

        let ratio = sampleRate / sourceFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(inputBuffer.frameLength) * ratio) + 4_096
        guard
            let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity)
        else {
            throw LoadError.unreadable("could not allocate a conversion buffer")
        }

        var supplied = false
        var conversionError: NSError?
        converter.convert(to: outputBuffer, error: &conversionError) { _, status in
            if supplied {
                status.pointee = .endOfStream
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return inputBuffer
        }

        if let conversionError {
            throw LoadError.unreadable(conversionError.localizedDescription)
        }
        guard let channel = outputBuffer.floatChannelData?[0], outputBuffer.frameLength > 0 else {
            throw LoadError.empty
        }
        return Array(UnsafeBufferPointer(start: channel, count: Int(outputBuffer.frameLength)))
    }
}
