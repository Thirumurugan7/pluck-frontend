import AVFoundation
import AudioEngineKit
import Observation
import SongKit
import SwiftUI

/// Plays a compiled timeline and reports where the playhead is.
///
/// The whole performance is rendered to one buffer up front rather than
/// scheduled note by note in realtime. That trades a little memory for two
/// things worth having: the audio cannot drift away from the chart, because
/// both come from the same compiled timeline; and the playhead is simply the
/// player's own sample position, so the falling chords are locked to the
/// waveform by construction rather than by a timer chasing it.
@MainActor
@Observable
final class PlaybackEngine {

    private(set) var timeline: Timeline?
    private(set) var isPlaying = false
    private(set) var song: Song?

    /// Practice speed. Changing it recompiles and re-renders.
    var tempoScale: Double = 1.0 {
        didSet {
            guard tempoScale != oldValue, let song else { return }
            reload(song: song, restart: false)
        }
    }

    var capo: Int = 0 {
        didSet {
            guard capo != oldValue, let song else { return }
            reload(song: song, restart: false)
        }
    }

    var countInBars: Int = 1

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var buffer: AVAudioPCMBuffer?
    private let sampleRate: Double = 44_100
    private var isEngineRunning = false

    /// Sample offset the current segment started from, so seeking and
    /// pause/resume report an absolute position rather than a relative one.
    private var segmentStartSample: AVAudioFramePosition = 0
    private var pausedAtSample: AVAudioFramePosition = 0

    init() {
        engine.attach(player)
        engine.connect(
            player,
            to: engine.mainMixerNode,
            format: AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
        )
    }

    // MARK: - Loading

    func load(song: Song) {
        reload(song: song, restart: true)
    }

    private func reload(song: Song, restart: Bool) {
        let wasPlaying = isPlaying
        let position = restart ? 0 : currentTime

        stop()
        self.song = song

        let compiled = TimelineCompiler.compile(
            song,
            options: .init(
                tempoScale: tempoScale,
                capoOverride: capo,
                countInBars: countInBars
            )
        )
        timeline = compiled

        let samples = TimelineRenderer.render(
            compiled,
            options: .init(
                synth: .init(sampleRate: sampleRate),
                clickMode: .countIn,
                tailSeconds: 2.5
            )
        )
        buffer = Self.makeBuffer(from: samples, sampleRate: sampleRate)

        if wasPlaying, !restart {
            seek(to: position)
            play()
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
            // Resuming: play only what remains, and remember the offset so the
            // reported time stays absolute.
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

    /// Restarts from the top, including the count-in.
    func restart() {
        let wasPlaying = isPlaying
        stop()
        if wasPlaying { play() }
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

    /// Seconds from the start of the count-in. Read every frame by the view.
    var currentTime: TimeInterval {
        Double(currentSample) / sampleRate
    }

    /// Seconds from the first beat of the song, negative during the count-in.
    var songTime: TimeInterval {
        guard let timeline else { return currentTime }
        return currentTime - Double(countInBars) * 4 * timeline.secondsPerBeat
    }

    var duration: TimeInterval {
        timeline?.duration ?? 0
    }

    // MARK: - Engine lifecycle

    private func startEngineIfNeeded() {
        guard !isEngineRunning else { return }
        do {
            try engine.start()
            isEngineRunning = true
        } catch {
            // Playback is the feature; failing to start it should not take the
            // screen down. The transport simply reports that nothing is playing.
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
            // Non-fatal: the engine may still produce sound on the default route.
        }
        #endif
    }
}
