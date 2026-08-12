import AVFoundation
import AudioEngineKit
import Observation
import SongKit
import SwiftUI

/// Plays a chart and reports where the playhead is.
///
/// Audio comes from an `AudioSource`: either synthesised from the chart, or a
/// recording the user already owns. Both are decoded to one buffer up front, so
/// the playhead is the player's own sample position and the chart cannot drift
/// away from what is sounding.
@MainActor
@Observable
final class PlaybackEngine {

    enum Source: Equatable {
        /// Generated from the chart. Tempo changes re-render.
        case synthesised
        /// A file the user chose. Tempo changes are done by time-stretching.
        case file(url: URL, name: String)

        var isFile: Bool {
            if case .file = self { return true }
            return false
        }

        var displayName: String {
            switch self {
            case .synthesised: "Backing track"
            case let .file(_, name): name
            }
        }
    }

    private(set) var timeline: Timeline?
    private(set) var isPlaying = false
    private(set) var song: Song?
    private(set) var source: Source = .synthesised
    /// Set when a chosen file could not be read, for the view to show.
    private(set) var loadFailure: String?

    /// Practice speed. Re-renders synthesised audio; time-stretches a file.
    var tempoScale: Double = 1.0 {
        didSet {
            guard tempoScale != oldValue, let song else { return }
            if source.isFile {
                // The chart is compiled in real-recording seconds, and the
                // stretch unit slows the audio. The playhead is measured in
                // source samples, so both slow together with nothing to sync.
                timePitch.rate = Float(tempoScale)
            } else {
                reload(song: song, restart: false)
            }
        }
    }

    var capo: Int = 0 {
        didSet {
            guard capo != oldValue, let song else { return }
            reload(song: song, restart: false)
        }
    }

    /// Seconds into the recording where the chart's first beat lands.
    ///
    /// A recording has an intro, a count-in, silence — the chart does not. This
    /// is the one number that ties them together, and it is why importing audio
    /// needs an alignment step at all.
    var alignmentOffset: TimeInterval = 0

    var countInBars: Int = 1

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private var buffer: AVAudioPCMBuffer?
    private let sampleRate: Double = 44_100
    private var isEngineRunning = false

    private var segmentStartSample: AVAudioFramePosition = 0
    private var pausedAtSample: AVAudioFramePosition = 0

    init() {
        engine.attach(player)
        engine.attach(timePitch)
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
        engine.connect(player, to: timePitch, format: format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: format)
    }

    // MARK: - Loading

    func load(song: Song) {
        reload(song: song, restart: true)
    }

    /// Switches to a recording the user owns. The chart is unchanged; only what
    /// sounds underneath it changes.
    func useFile(url: URL, name: String, alignment: TimeInterval = 0) {
        source = .file(url: url, name: name)
        tempoScale = 1.0
        timePitch.rate = 1.0
        alignmentOffset = alignment
        if let song { reload(song: song, restart: true) }
    }

    func useSynthesisedBacking() {
        source = .synthesised
        timePitch.rate = 1.0
        alignmentOffset = 0
        if let song { reload(song: song, restart: true) }
    }

    private func reload(song: Song, restart: Bool) {
        let wasPlaying = isPlaying
        let position = restart ? 0 : currentTime

        stop()
        self.song = song
        loadFailure = nil

        // A recording plays at its own speed, so the chart is compiled in real
        // seconds and the stretch unit does the slowing. Synthesised audio is
        // re-rendered instead, which sounds better than stretching.
        let compileScale = source.isFile ? 1.0 : tempoScale
        // A count-in makes no sense over a recording that already has an intro.
        let bars = source.isFile ? 0 : countInBars

        let compiled = TimelineCompiler.compile(
            song,
            options: .init(
                tempoScale: compileScale,
                capoOverride: capo,
                countInBars: bars
            )
        )
        timeline = compiled

        do {
            let samples = try makeSource(for: compiled).loadSamples(sampleRate: sampleRate)
            buffer = Self.makeBuffer(from: samples, sampleRate: sampleRate)
        } catch {
            loadFailure = error.localizedDescription
            buffer = nil
            // Fall back rather than leaving the screen silent and inexplicable.
            source = .synthesised
            if let fallback = try? SynthesisedAudioSource(timeline: compiled, options: synthOptions)
                .loadSamples(sampleRate: sampleRate) {
                buffer = Self.makeBuffer(from: fallback, sampleRate: sampleRate)
            }
        }

        if wasPlaying, !restart {
            seek(to: position)
            play()
        }
    }

    private var synthOptions: TimelineRenderer.Options {
        .init(clickMode: .countIn, tailSeconds: 2.5)
    }

    private func makeSource(for timeline: Timeline) -> AudioSource {
        switch source {
        case .synthesised:
            SynthesisedAudioSource(timeline: timeline, options: synthOptions)
        case let .file(url, _):
            FileAudioSource(url: url)
        }
    }

    private static func makeBuffer(from samples: [Float], sampleRate: Double) -> AVAudioPCMBuffer? {
        guard
            !samples.isEmpty,
            let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
            let buffer = AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: AVAudioFrameCount(samples.count)
            ),
            let channel = buffer.floatChannelData?[0]
        else { return nil }

        samples.withUnsafeBufferPointer { source in
            channel.update(from: source.baseAddress!, count: samples.count)
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }

    // MARK: - Transport

    func play() {
        guard let buffer, !isPlaying else { return }

        configureAudioSession()
        startEngineIfNeeded()

        let startFrame = min(pausedAtSample, AVAudioFramePosition(buffer.frameLength) - 1)
        segmentStartSample = max(0, startFrame)

        if segmentStartSample > 0 {
            let remaining = AVAudioFrameCount(
                AVAudioFramePosition(buffer.frameLength) - segmentStartSample
            )
            guard
                let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
                let segment = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: remaining),
                let source = buffer.floatChannelData?[0],
                let destination = segment.floatChannelData?[0]
            else { return }

            destination.update(from: source + Int(segmentStartSample), count: Int(remaining))
            segment.frameLength = remaining
            player.scheduleBuffer(segment, at: nil, options: []) { [weak self] in
                Task { @MainActor in self?.handlePlaybackFinished() }
            }
        } else {
            player.scheduleBuffer(buffer, at: nil, options: []) { [weak self] in
                Task { @MainActor in self?.handlePlaybackFinished() }
            }
        }

        player.play()
        isPlaying = true
    }

    func pause() {
        guard isPlaying else { return }
        pausedAtSample = currentSample
        player.stop()
        isPlaying = false
    }

    func stop() {
        player.stop()
        isPlaying = false
        pausedAtSample = 0
        segmentStartSample = 0
    }

    func togglePlayback() {
        isPlaying ? pause() : play()
    }

    func seek(to time: TimeInterval) {
        let wasPlaying = isPlaying
        player.stop()
        isPlaying = false
        pausedAtSample = AVAudioFramePosition(max(0, time) * sampleRate)
        if wasPlaying { play() }
    }

    func restart() {
        let wasPlaying = isPlaying
        stop()
        if wasPlaying { play() }
    }

    /// Shifts the chart against the recording, for pulling it into line by ear.
    func nudgeAlignment(by seconds: TimeInterval) {
        alignmentOffset = max(0, alignmentOffset + seconds)
    }

    /// Sets alignment from where playback currently is — tap on the first beat.
    func markAlignmentHere() {
        alignmentOffset = max(0, audioTime)
    }

    private func handlePlaybackFinished() {
        guard isPlaying else { return }
        stop()
    }

    // MARK: - Position

    private var currentSample: AVAudioFramePosition {
        guard
            isPlaying,
            let nodeTime = player.lastRenderTime,
            let playerTime = player.playerTime(forNodeTime: nodeTime)
        else { return pausedAtSample }
        return segmentStartSample + playerTime.sampleTime
    }

    /// Position within the audio itself.
    var audioTime: TimeInterval {
        Double(currentSample) / sampleRate
    }

    /// Position within the chart. Over a recording these differ by the
    /// alignment offset; over synthesised audio they are the same thing.
    var currentTime: TimeInterval {
        source.isFile ? audioTime - alignmentOffset : audioTime
    }

    var duration: TimeInterval {
        guard let buffer else { return timeline?.duration ?? 0 }
        return Double(buffer.frameLength) / sampleRate
    }

    // MARK: - Engine lifecycle

    private func startEngineIfNeeded() {
        guard !isEngineRunning else { return }
        do {
            try engine.start()
            isEngineRunning = true
        } catch {
            isEngineRunning = false
            isPlaying = false
        }
    }

    private func configureAudioSession() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            // .playback so practice keeps sounding with the ringer switch
            // silenced — a guitar app that goes quiet on silent mode is broken.
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            // Non-fatal: the engine may still reach the default route.
        }
        #endif
    }
}
