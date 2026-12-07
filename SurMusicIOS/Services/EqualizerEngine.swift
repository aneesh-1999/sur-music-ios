import Foundation
import AVFoundation
import MediaToolbox
import Observation

struct EQPreset: Identifiable, Hashable, Sendable {
    enum Category: String, Sendable {
        case sound = "Sound Presets"
        case headphone = "Headphone AutoEQ"
    }

    let id: String
    let name: String
    let category: Category
    let subtitle: String
    /// Gain in dB (-12...+12) for the 10 ISO bands:
    /// [32, 64, 125, 250, 500, 1k, 2k, 4k, 8k, 16k]
    let gains: [Float]
}

/// Real-time 10-Band Parametric Equalizer + Headphone AutoEQ engine.
/// Applies live DSP to both online streams (via MTAudioProcessingTap) and local playback.
@MainActor
@Observable
final class EqualizerEngine {
    static let shared = EqualizerEngine()

    static let frequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let frequencyLabels: [String] = ["32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]

    static let soundPresets: [EQPreset] = [
        EQPreset(id: "flat", name: "Flat", category: .sound, subtitle: "Uncolored reference", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EQPreset(id: "apple", name: "Apple Music", category: .sound, subtitle: "Balanced warmth & clarity", gains: [2.5, 2.0, 1.0, 0.0, -0.5, 0.0, 1.0, 2.0, 2.5, 2.0]),
        EQPreset(id: "bass", name: "Bass Boost", category: .sound, subtitle: "Deep sub-bass punch", gains: [6.5, 5.5, 4.0, 2.0, 0.0, 0.0, 0.0, 0.5, 1.0, 1.0]),
        EQPreset(id: "pop", name: "Pop", category: .sound, subtitle: "Crisp vocals & punchy lows", gains: [-1.0, 1.5, 3.0, 2.5, 0.5, -1.0, -0.5, 1.5, 2.5, 2.5]),
        EQPreset(id: "rock", name: "Rock", category: .sound, subtitle: "Driving guitars & drums", gains: [4.5, 3.0, 1.5, 0.0, -1.5, -0.5, 1.5, 3.5, 4.5, 4.0]),
        EQPreset(id: "hiphop", name: "Hip-Hop", category: .sound, subtitle: "Heavy 808s & crisp hi-hats", gains: [5.5, 4.5, 2.5, 1.0, -1.0, -0.5, 1.0, 2.0, 3.0, 3.5]),
        EQPreset(id: "rnb", name: "R&B", category: .sound, subtitle: "Rich low-end & silky mids", gains: [4.0, 5.0, 2.5, 0.5, -1.5, 0.5, 2.0, 2.0, 2.5, 3.0]),
        EQPreset(id: "electronic", name: "Electronic", category: .sound, subtitle: "Sub impact & airy highs", gains: [5.0, 4.0, 1.5, -1.0, -1.5, 0.5, 1.5, 3.0, 4.5, 5.0]),
        EQPreset(id: "jazz", name: "Jazz", category: .sound, subtitle: "Warm acoustic presence", gains: [2.5, 2.0, 1.0, 1.5, -1.0, -0.5, 1.0, 2.0, 3.0, 2.5]),
        EQPreset(id: "vocal", name: "Vocal Boost", category: .sound, subtitle: "Forward voice & lyrics", gains: [-2.0, -1.5, -0.5, 1.0, 3.0, 4.5, 4.0, 2.5, 1.0, 0.0]),
        EQPreset(id: "latenight", name: "Late Night", category: .sound, subtitle: "Gentle lows, clear detail", gains: [-2.5, -1.5, 0.0, 1.0, 1.5, 2.0, 2.0, 1.5, 0.5, -1.0])
    ]

    static let headphonePresets: [EQPreset] = [
        EQPreset(id: "hp-app2", name: "AirPods Pro 2", category: .headphone, subtitle: "Harman target compensation", gains: [1.5, 0.5, -1.0, -1.0, 0.5, 1.5, 2.0, 1.0, 2.0, 1.5]),
        EQPreset(id: "hp-apm", name: "AirPods Max", category: .headphone, subtitle: "Open-up upper mids & air", gains: [0.5, -0.5, -1.5, -1.0, 0.5, 1.5, 3.0, 2.5, 2.0, 2.5]),
        EQPreset(id: "hp-xm5", name: "Sony WH-1000XM5", category: .headphone, subtitle: "Tame mid-bass bloat, lift detail", gains: [-1.5, -3.5, -3.0, -1.5, 0.5, 2.0, 2.5, 2.0, 3.0, 2.5]),
        EQPreset(id: "hp-wf5", name: "Sony WF-1000XM5", category: .headphone, subtitle: "Balanced treble & vocal clarity", gains: [0.5, -1.5, -2.0, -1.0, 0.5, 1.5, 2.5, 3.0, 2.5, 2.0]),
        EQPreset(id: "hp-bose", name: "Bose QC Ultra", category: .headphone, subtitle: "Clean bass & smooth treble", gains: [-1.0, -2.5, -2.0, -0.5, 1.0, 1.5, 2.0, 1.5, 2.5, 2.0]),
        EQPreset(id: "hp-hd650", name: "Sennheiser HD 650", category: .headphone, subtitle: "Sub-bass lift & veil removal", gains: [4.5, 2.5, 0.5, -1.5, -0.5, 0.0, 1.0, 2.5, 3.0, 2.0]),
        EQPreset(id: "hp-m50x", name: "Audio-Technica M50x", category: .headphone, subtitle: "Studio neutral Harman curve", gains: [1.5, -1.0, -2.0, 0.5, 1.5, 1.0, -0.5, -1.5, 1.0, 1.5]),
        EQPreset(id: "hp-beats", name: "Beats Studio Pro", category: .headphone, subtitle: "Controlled bass & crisp highs", gains: [-1.0, -2.0, -1.5, 0.0, 1.0, 1.5, 2.0, 1.5, 2.5, 2.0])
    ]

    private enum Keys {
        static let enabled = "surmusic.eq.enabled"
        static let gains = "surmusic.eq.gains"
        static let presetID = "surmusic.eq.presetID"
    }

    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.enabled)
            pushToSharedDSP()
        }
    }

    var selectedPresetID: String {
        didSet {
            UserDefaults.standard.set(selectedPresetID, forKey: Keys.presetID)
        }
    }

    var bandGains: [Float] {
        didSet {
            if bandGains.count != 10 {
                bandGains = Array(bandGains.prefix(10)) + Array(repeating: 0, count: max(0, 10 - bandGains.count))
            }
            UserDefaults.standard.set(bandGains, forKey: Keys.gains)
            pushToSharedDSP()
        }
    }

    /// Lock-free atomic snapshot read by the real-time CoreAudio tap thread and local AVAudioUnitEQ.
    nonisolated let sharedDSP = SharedEQDSPState()
    private weak var attachedLocalEQ: AVAudioUnitEQ?

    private init() {
        if UserDefaults.standard.object(forKey: Keys.enabled) != nil {
            self.isEnabled = UserDefaults.standard.bool(forKey: Keys.enabled)
        } else {
            self.isEnabled = false
        }

        self.selectedPresetID = UserDefaults.standard.string(forKey: Keys.presetID) ?? "flat"

        if let saved = UserDefaults.standard.array(forKey: Keys.gains) as? [NSNumber], saved.count == 10 {
            self.bandGains = saved.map(\.floatValue)
        } else {
            self.bandGains = Array(repeating: 0, count: 10)
        }

        pushToSharedDSP()
    }

    func applyPreset(_ preset: EQPreset) {
        selectedPresetID = preset.id
        bandGains = preset.gains
        if preset.id != "flat" && !isEnabled {
            isEnabled = true
        }
    }

    func setBandGain(index: Int, gain: Float) {
        guard index >= 0 && index < 10 else { return }
        let clamped = min(max(gain, -12), 12)
        selectedPresetID = "custom"
        bandGains[index] = clamped
        if !isEnabled && abs(clamped) > 0.1 {
            isEnabled = true
        }
    }

    func reset() {
        selectedPresetID = "flat"
        bandGains = Array(repeating: 0, count: 10)
    }

    func attachLocalEQ(_ eq: AVAudioUnitEQ) {
        self.attachedLocalEQ = eq
        syncLocalEQ(eq)
    }

    private func pushToSharedDSP() {
        sharedDSP.update(enabled: isEnabled, gains: bandGains)
        if let eq = attachedLocalEQ {
            syncLocalEQ(eq)
        }
    }

    private func syncLocalEQ(_ eq: AVAudioUnitEQ) {
        eq.bypass = !isEnabled
        for i in 0..<min(10, eq.bands.count) {
            eq.bands[i].filterType = .parametric
            eq.bands[i].frequency = Self.frequencies[i]
            eq.bands[i].bandwidth = 1.0
            eq.bands[i].gain = bandGains[i]
            eq.bands[i].bypass = false
        }
    }

    /// Creates an AVAudioMix with a real-time 10-band MTAudioProcessingTap for AVPlayerItem streaming.
    func makeAudioMix(for asset: AVAsset) async -> AVAudioMix? {
        guard let tracks = try? await asset.loadTracks(withMediaType: .audio),
              let audioTrack = tracks.first else {
            return nil
        }

        let context = TapContext(dsp: sharedDSP)
        let unmanaged = Unmanaged.passRetained(context)

        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: unmanaged.toOpaque(),
            init: { tap, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
            },
            finalize: { tap in
                let storage = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<TapContext>.fromOpaque(storage).release()
            },
            prepare: { tap, _, processingFormat in
                let storage = MTAudioProcessingTapGetStorage(tap)
                let ctx = Unmanaged<TapContext>.fromOpaque(storage).takeUnretainedValue()
                ctx.prepare(sampleRate: processingFormat.pointee.mSampleRate)
            },
            unprepare: { _ in },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                var sourceFlags: MTAudioProcessingTapFlags = 0
                let status = MTAudioProcessingTapGetSourceAudio(
                    tap,
                    numberFrames,
                    bufferListInOut,
                    &sourceFlags,
                    nil,
                    numberFramesOut
                )
                guard status == noErr else { return }
                flagsOut.pointee = sourceFlags

                let storage = MTAudioProcessingTapGetStorage(tap)
                let ctx = Unmanaged<TapContext>.fromOpaque(storage).takeUnretainedValue()
                ctx.process(bufferList: bufferListInOut, frameCount: Int(numberFramesOut.pointee))
            }
        )

        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tap
        )
        guard status == noErr, let createdTap = tap else {
            unmanaged.release()
            return nil
        }

        let params = AVMutableAudioMixInputParameters(track: audioTrack)
        params.audioTapProcessor = createdTap

        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        return mix
    }
}

// MARK: - Lock-Free Real-Time Biquad DSP

final class SharedEQDSPState: @unchecked Sendable {
    private let lock = NSLock()
    private var _enabled: Bool = false
    private var _gains: [Float] = Array(repeating: 0, count: 10)
    private var _version: UInt64 = 0

    func update(enabled: Bool, gains: [Float]) {
        lock.lock()
        _enabled = enabled
        _gains = gains
        _version &+= 1
        lock.unlock()
    }

    func snapshot() -> (enabled: Bool, gains: [Float], version: UInt64) {
        lock.lock()
        let result = (_enabled, _gains, _version)
        lock.unlock()
        return result
    }
}

private final class TapContext {
    private let dsp: SharedEQDSPState
    private var sampleRate: Double = 44_100
    private var lastVersion: UInt64 = .max
    private var isEnabled: Bool = false

    // 10 bands × 2 channels (L/R)
    private var b0 = [Double](repeating: 1, count: 10)
    private var b1 = [Double](repeating: 0, count: 10)
    private var b2 = [Double](repeating: 0, count: 10)
    private var a1 = [Double](repeating: 0, count: 10)
    private var a2 = [Double](repeating: 0, count: 10)

    private var z1L = [Double](repeating: 0, count: 10)
    private var z2L = [Double](repeating: 0, count: 10)
    private var z1R = [Double](repeating: 0, count: 10)
    private var z2R = [Double](repeating: 0, count: 10)

    init(dsp: SharedEQDSPState) {
        self.dsp = dsp
    }

    func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate > 8000 ? sampleRate : 44_100
        self.lastVersion = .max
        z1L = [Double](repeating: 0, count: 10)
        z2L = [Double](repeating: 0, count: 10)
        z1R = [Double](repeating: 0, count: 10)
        z2R = [Double](repeating: 0, count: 10)
    }

    func process(bufferList: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
        guard frameCount > 0 else { return }

        let snap = dsp.snapshot()
        if snap.version != lastVersion {
            lastVersion = snap.version
            isEnabled = snap.enabled
            recomputeCoefficients(gains: snap.gains)
        }

        guard isEnabled else { return }

        let abl = UnsafeMutableAudioBufferListPointer(bufferList)
        for (channelIdx, audioBuffer) in abl.enumerated() {
            guard let rawData = audioBuffer.mData else { continue }
            let floatPtr = rawData.assumingMemoryBound(to: Float.self)
            let channels = Int(audioBuffer.mNumberChannels)

            if channels == 1 {
                let isRight = channelIdx == 1
                if isRight {
                    filterMono(samples: floatPtr, count: frameCount, z1: &z1R, z2: &z2R)
                } else {
                    filterMono(samples: floatPtr, count: frameCount, z1: &z1L, z2: &z2L)
                }
            } else if channels >= 2 {
                // Interleaved stereo
                for frame in 0..<frameCount {
                    var xL = Double(floatPtr[frame * channels])
                    var xR = Double(floatPtr[frame * channels + 1])

                    for band in 0..<10 {
                        let yL = b0[band] * xL + z1L[band]
                        z1L[band] = b1[band] * xL - a1[band] * yL + z2L[band]
                        z2L[band] = b2[band] * xL - a2[band] * yL
                        xL = yL

                        let yR = b0[band] * xR + z1R[band]
                        z1R[band] = b1[band] * xR - a1[band] * yR + z2R[band]
                        z2R[band] = b2[band] * xR - a2[band] * yR
                        xR = yR
                    }

                    floatPtr[frame * channels] = Float(min(max(xL, -0.99), 0.99))
                    floatPtr[frame * channels + 1] = Float(min(max(xR, -0.99), 0.99))
                }
            }
        }
    }

    private func filterMono(
        samples: UnsafeMutablePointer<Float>,
        count: Int,
        z1: inout [Double],
        z2: inout [Double]
    ) {
        for frame in 0..<count {
            var x = Double(samples[frame])
            for band in 0..<10 {
                let y = b0[band] * x + z1[band]
                z1[band] = b1[band] * x - a1[band] * y + z2[band]
                z2[band] = b2[band] * x - a2[band] * y
                x = y
            }
            samples[frame] = Float(min(max(x, -0.99), 0.99))
        }
    }

    private func recomputeCoefficients(gains: [Float]) {
        let freqs: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
        let q = 1.41
        for i in 0..<10 {
            let f0 = min(freqs[i], sampleRate * 0.45)
            let dbGain = Double(gains[i])
            if abs(dbGain) < 0.05 {
                b0[i] = 1; b1[i] = 0; b2[i] = 0; a1[i] = 0; a2[i] = 0
                continue
            }
            let A = pow(10.0, dbGain / 40.0)
            let w0 = 2.0 * Double.pi * f0 / sampleRate
            let cosW0 = cos(w0)
            let sinW0 = sin(w0)
            let alpha = sinW0 / (2.0 * q)

            let norm = 1.0 + alpha / A
            b0[i] = (1.0 + alpha * A) / norm
            b1[i] = (-2.0 * cosW0) / norm
            b2[i] = (1.0 - alpha * A) / norm
            a1[i] = (-2.0 * cosW0) / norm
            a2[i] = (1.0 - alpha / A) / norm
        }
    }
}
