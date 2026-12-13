import Foundation
import AVFoundation

/// Local/downloaded audio file player built on AVAudioEngine + AVAudioUnitTimePitch + 15-band AVAudioUnitEQ.
/// Enables independent tempo (rate) and pitch shifting (-12...+12 semitones) without altering playback logic.
@MainActor
final class LocalTimePitchPlayer {
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private let eq = AVAudioUnitEQ(numberOfBands: EqualizerEngine.bandCount)
    private let audioFile: AVAudioFile

    let duration: TimeInterval
    var onFinished: (() -> Void)?

    private var startFrameOffset: AVAudioFramePosition = 0
    private var scheduleGeneration: Int = 0
    private(set) var isPlaying: Bool = false

    var volume: Float = 1.0 {
        didSet {
            engine.mainMixerNode.outputVolume = min(max(volume, 0), 1)
        }
    }

    var rate: Float = 1.0 {
        didSet {
            timePitch.rate = min(max(rate, 0.25), 4.0)
        }
    }

    var pitchSemitones: Float = 0.0 {
        didSet {
            timePitch.pitch = min(max(pitchSemitones, -12), 12) * 100.0
        }
    }

    init(fileURL: URL, rate: Float = 1.0, pitchSemitones: Float = 0.0, volume: Float = 1.0) throws {
        let file = try AVAudioFile(forReading: fileURL)
        self.audioFile = file
        let sr = file.processingFormat.sampleRate
        self.duration = sr > 0 ? Double(file.length) / sr : 0

        self.rate = rate
        self.pitchSemitones = pitchSemitones
        self.volume = volume

        timePitch.rate = min(max(rate, 0.25), 4.0)
        timePitch.pitch = min(max(pitchSemitones, -12), 12) * 100.0
        engine.mainMixerNode.outputVolume = min(max(volume, 0), 1)

        EqualizerEngine.shared.attachLocalEQ(eq)

        engine.attach(playerNode)
        engine.attach(timePitch)
        engine.attach(eq)

        let format = file.processingFormat
        engine.connect(playerNode, to: timePitch, format: format)
        engine.connect(timePitch, to: eq, format: format)
        engine.connect(eq, to: engine.mainMixerNode, format: format)
        engine.prepare()
    }

    var currentTime: TimeInterval {
        let sr = audioFile.processingFormat.sampleRate
        guard sr > 0 else { return 0 }
        if let nodeTime = playerNode.lastRenderTime,
           let playerTime = playerNode.playerTime(forNodeTime: nodeTime) {
            let secs = Double(startFrameOffset + playerTime.sampleTime) / sr
            return min(max(secs, 0), duration)
        }
        return min(max(Double(startFrameOffset) / sr, 0), duration)
    }

    func play(from time: TimeInterval? = nil) throws {
        if let time {
            scheduleFrom(time: time)
        } else if scheduleGeneration == 0 {
            scheduleFrom(time: 0)
        }
        if !engine.isRunning {
            try engine.start()
        }
        playerNode.play()
        isPlaying = true
    }

    func pause() {
        let pos = currentTime
        playerNode.pause()
        isPlaying = false
        let sr = audioFile.processingFormat.sampleRate
        if sr > 0 {
            startFrameOffset = AVAudioFramePosition(pos * sr)
        }
    }

    func seek(to time: TimeInterval) {
        let wasPlaying = isPlaying
        scheduleFrom(time: time)
        if wasPlaying {
            if !engine.isRunning {
                try? engine.start()
            }
            playerNode.play()
            isPlaying = true
        }
    }

    func stop() {
        scheduleGeneration += 1
        playerNode.stop()
        engine.stop()
        isPlaying = false
    }

    private func scheduleFrom(time: TimeInterval) {
        let clamped = min(max(time, 0), max(0, duration - 0.05))
        let sr = audioFile.processingFormat.sampleRate
        let startFrame = AVAudioFramePosition(clamped * sr)
        let remainingFrames = AVAudioFrameCount(max(0, audioFile.length - startFrame))

        scheduleGeneration += 1
        let gen = scheduleGeneration
        playerNode.stop()
        startFrameOffset = startFrame

        guard remainingFrames > 0 else {
            onFinished?()
            return
        }

        playerNode.scheduleSegment(
            audioFile,
            startingFrame: startFrame,
            frameCount: remainingFrames,
            at: nil
        ) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.scheduleGeneration == gen, self.isPlaying else { return }
                self.isPlaying = false
                self.onFinished?()
            }
        }
    }
}
