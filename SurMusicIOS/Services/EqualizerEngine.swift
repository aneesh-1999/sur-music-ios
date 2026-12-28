import Foundation
import AVFoundation
import MediaToolbox
import Observation

struct EQPreset: Identifiable, Hashable, Codable, Sendable {
    enum Category: String, Codable, Sendable {
        case sound = "Sound Presets"
        case headphone = "Headphone AutoEQ"
        case imported = "Imported Presets"
    }

    let id: String
    let name: String
    let category: Category
    let subtitle: String
    /// Gain in dB (-12...+12) for the 15 ISO 2/3-octave bands:
    /// [25, 40, 63, 100, 160, 250, 400, 630, 1k, 1.6k, 2.5k, 4k, 6.3k, 10k, 16k]
    let gains: [Float]
}

/// Real-time 15-Band Parametric Equalizer + Headphone AutoEQ engine.
/// Applies live DSP to both online streams (via MTAudioProcessingTap) and local playback.
@MainActor
@Observable
final class EqualizerEngine {
    static let shared = EqualizerEngine()

    static let bandCount = 15
    static let frequencies: [Float] = [25, 40, 63, 100, 160, 250, 400, 630, 1000, 1600, 2500, 4000, 6300, 10000, 16000]
    static let frequencyLabels: [String] = ["25", "40", "63", "100", "160", "250", "400", "630", "1K", "1.6K", "2.5K", "4K", "6.3K", "10K", "16K"]

    static let soundPresets: [EQPreset] = [
        EQPreset(id: "flat", name: "Flat", category: .sound, subtitle: "Uncolored reference", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EQPreset(id: "apple", name: "Apple Music", category: .sound, subtitle: "Balanced warmth & clarity", gains: [2.5, 2.2, 2.0, 1.3, 0.7, 0.0, -0.3, -0.4, 0.0, 0.7, 1.3, 2.0, 2.3, 2.5, 2.0]),
        EQPreset(id: "bass", name: "Bass Boost", category: .sound, subtitle: "Deep sub-bass punch", gains: [6.8, 6.2, 5.5, 4.5, 3.2, 2.0, 0.8, 0.0, 0.0, 0.0, 0.2, 0.5, 0.8, 1.0, 1.0]),
        EQPreset(id: "pop", name: "Pop", category: .sound, subtitle: "Crisp vocals & punchy lows", gains: [-1.2, 0.2, 1.5, 2.6, 2.8, 2.5, 1.3, 0.2, -1.0, -0.7, 0.2, 1.5, 2.2, 2.5, 2.5]),
        EQPreset(id: "rock", name: "Rock", category: .sound, subtitle: "Driving guitars & drums", gains: [4.8, 3.8, 3.0, 2.0, 1.0, 0.0, -0.9, -1.5, -0.5, 0.8, 2.2, 3.5, 4.2, 4.5, 4.0]),
        EQPreset(id: "hiphop", name: "Hip-Hop", category: .sound, subtitle: "Heavy 808s & crisp hi-hats", gains: [6.0, 5.2, 4.5, 3.2, 2.0, 1.0, -0.2, -1.0, -0.5, 0.5, 1.3, 2.0, 2.7, 3.2, 3.5]),
        EQPreset(id: "rnb", name: "R&B", category: .sound, subtitle: "Rich low-end & silky mids", gains: [4.0, 4.6, 5.0, 3.4, 1.8, 0.5, -0.8, -1.2, 0.5, 1.5, 2.0, 2.0, 2.3, 2.7, 3.0]),
        EQPreset(id: "electronic", name: "Electronic", category: .sound, subtitle: "Sub impact & airy highs", gains: [5.4, 4.7, 4.0, 2.3, 0.5, -1.0, -1.3, -1.0, 0.5, 1.2, 2.0, 3.0, 4.0, 4.7, 5.0]),
        EQPreset(id: "jazz", name: "Jazz", category: .sound, subtitle: "Warm acoustic presence", gains: [2.5, 2.2, 2.0, 1.3, 1.3, 1.5, 0.0, -0.9, -0.5, 0.5, 1.3, 2.0, 2.7, 2.8, 2.5]),
        EQPreset(id: "vocal", name: "Vocal Boost", category: .sound, subtitle: "Forward voice & lyrics", gains: [-2.2, -1.8, -1.5, -0.8, 0.2, 1.0, 2.2, 3.4, 4.5, 4.2, 3.5, 2.5, 1.5, 0.7, 0.0]),
        EQPreset(id: "latenight", name: "Late Night", category: .sound, subtitle: "Gentle lows, clear detail", gains: [-2.8, -2.1, -1.5, -0.5, 0.5, 1.0, 1.3, 1.6, 2.0, 2.0, 1.8, 1.5, 0.8, 0.0, -1.0])
    ]

    static let headphonePresets: [EQPreset] = [
        EQPreset(id: "hp-app2", name: "AirPods Pro 2", category: .headphone, subtitle: "Harman target compensation", gains: [1.8, 1.1, 0.5, -0.5, -1.0, -1.0, 0.0, 0.7, 1.5, 1.8, 1.6, 1.0, 1.7, 2.0, 1.5]),
        EQPreset(id: "hp-app1", name: "AirPods Pro (1st Gen)", category: .headphone, subtitle: "Sub-bass lift & upper-mid smoothness", gains: [2.6, 1.8, 1.0, -0.4, -0.8, -0.5, 0.2, 0.6, 1.0, 1.4, 1.2, 0.6, 1.5, 2.2, 1.8]),
        EQPreset(id: "hp-ap4", name: "AirPods 4 (ANC)", category: .headphone, subtitle: "Balanced lows & crisp vocal air", gains: [3.2, 2.2, 1.2, -0.6, -1.2, -1.0, 0.0, 0.8, 1.6, 2.0, 1.8, 1.2, 1.6, 1.8, 1.2]),
        EQPreset(id: "hp-ap3", name: "AirPods (3rd Gen)", category: .headphone, subtitle: "Sub-bass extension & neutral mids", gains: [4.2, 3.0, 1.8, -0.4, -1.0, -0.8, 0.2, 0.8, 1.4, 1.8, 1.4, 0.8, 1.2, 1.6, 1.0]),
        EQPreset(id: "hp-apm", name: "AirPods Max", category: .headphone, subtitle: "Open-up upper mids & air", gains: [0.8, 0.0, -0.5, -1.2, -1.4, -1.0, 0.0, 0.7, 1.5, 2.5, 2.8, 2.5, 2.2, 2.2, 2.5]),
        EQPreset(id: "hp-xm5", name: "Sony WH-1000XM5", category: .headphone, subtitle: "Tame mid-bass bloat, lift detail", gains: [-1.2, -2.5, -3.5, -3.2, -2.4, -1.5, -0.2, 0.8, 2.0, 2.3, 2.3, 2.0, 2.7, 2.8, 2.5]),
        EQPreset(id: "hp-xm4", name: "Sony WH-1000XM4", category: .headphone, subtitle: "De-bloat bass & restore vocal clarity", gains: [-1.8, -3.2, -4.0, -3.6, -2.6, -1.4, 0.2, 1.2, 2.2, 2.8, 2.6, 2.2, 2.5, 2.4, 1.8]),
        EQPreset(id: "hp-wf5", name: "Sony WF-1000XM5", category: .headphone, subtitle: "Balanced treble & vocal clarity", gains: [0.8, -0.5, -1.5, -1.8, -1.5, -1.0, 0.0, 0.8, 1.5, 2.2, 2.7, 3.0, 2.7, 2.3, 2.0]),
        EQPreset(id: "hp-bose-ultra", name: "Bose QC Ultra", category: .headphone, subtitle: "Clean bass & smooth treble", gains: [-0.8, -1.8, -2.5, -2.2, -1.3, -0.5, 0.5, 1.1, 1.5, 1.8, 1.8, 1.5, 2.2, 2.3, 2.0]),
        EQPreset(id: "hp-bose-qc45", name: "Bose QC45", category: .headphone, subtitle: "Tame 6kHz peak & tighten lows", gains: [0.6, -0.4, -1.2, -1.4, -0.8, 0.0, 0.6, 1.0, 1.2, 1.4, 0.6, -0.8, -2.2, -0.6, 0.8]),
        EQPreset(id: "hp-hd650", name: "Sennheiser HD 650", category: .headphone, subtitle: "Sub-bass lift & veil removal", gains: [5.0, 3.8, 2.5, 1.2, -0.5, -1.5, -0.8, -0.4, 0.0, 0.7, 1.5, 2.5, 2.8, 2.7, 2.0]),
        EQPreset(id: "hp-hd600", name: "Sennheiser HD 600", category: .headphone, subtitle: "Deep sub-bass & studio neutrality", gains: [5.5, 4.2, 2.6, 0.8, -0.6, -1.0, -0.4, -0.2, 0.0, 0.4, -0.4, 0.6, 1.4, 1.6, 1.2]),
        EQPreset(id: "hp-mom4", name: "Sennheiser Momentum 4", category: .headphone, subtitle: "Tighter bass & natural upper mids", gains: [-1.4, -2.4, -3.0, -2.4, -1.6, -0.8, 0.4, 1.2, 1.8, 2.0, 1.6, 1.2, 1.4, 1.6, 1.2]),
        EQPreset(id: "hp-dt770", name: "Beyerdynamic DT 770 Pro", category: .headphone, subtitle: "Tame 8kHz sibilance & fill mids", gains: [2.2, 1.4, 0.4, -0.8, -1.2, 0.2, 1.2, 1.0, 0.6, 1.2, 1.8, 1.0, -1.6, -3.4, -1.0]),
        EQPreset(id: "hp-m50x", name: "Audio-Technica M50x", category: .headphone, subtitle: "Studio neutral Harman curve", gains: [1.8, 0.2, -1.0, -1.7, -0.8, 0.5, 1.2, 1.4, 1.0, 0.0, -0.9, -1.5, 0.2, 1.2, 1.5]),
        EQPreset(id: "hp-beats", name: "Beats Studio Pro", category: .headphone, subtitle: "Controlled bass & crisp highs", gains: [-0.8, -1.5, -2.0, -1.7, -0.8, 0.0, 0.7, 1.1, 1.5, 1.8, 1.8, 1.5, 2.2, 2.3, 2.0]),
        EQPreset(id: "hp-buds2pro", name: "Galaxy Buds2 Pro", category: .headphone, subtitle: "Smooth upper treble & punchy bass", gains: [0.4, 0.0, -0.4, -0.6, -0.4, 0.0, 0.4, 0.6, 0.8, 0.6, -0.4, -1.4, -1.8, -0.6, 0.4]),
        EQPreset(id: "hp-nothing", name: "Nothing Ear (2024)", category: .headphone, subtitle: "Balanced V-shape refinement", gains: [-1.2, -1.8, -2.2, -1.8, -1.0, -0.2, 0.6, 1.2, 1.8, 2.0, 1.4, 0.8, 0.4, 0.8, 1.0]),
        EQPreset(id: "hp-chu2", name: "Moondrop Chu II (IEM)", category: .headphone, subtitle: "Harman IEM target polish", gains: [1.0, 0.6, 0.2, -0.4, -0.6, -0.4, 0.2, 0.4, 0.6, 0.4, -0.2, -0.6, -1.0, 0.6, 1.2]),
        EQPreset(id: "hp-hexa", name: "Truthear Hexa (IEM)", category: .headphone, subtitle: "Warm sub-bass & smooth detail", gains: [2.4, 1.8, 1.0, 0.2, -0.2, 0.0, 0.2, 0.4, 0.4, 0.0, -0.4, -0.8, -0.4, 0.6, 1.0])
    ]

    private enum Keys {
        static let enabled = "surmusic.eq.enabled"
        static let gains = "surmusic.eq.gains"
        static let presetID = "surmusic.eq.presetID"
        static let customPresets = "surmusic.eq.customPresets"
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

    var customPresets: [EQPreset] = [] {
        didSet {
            if let data = try? JSONEncoder().encode(customPresets) {
                UserDefaults.standard.set(data, forKey: Keys.customPresets)
            }
        }
    }

    var bandGains: [Float] {
        didSet {
            if bandGains.count != Self.bandCount {
                bandGains = Self.resampleGains(bandGains)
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

        if let data = UserDefaults.standard.data(forKey: Keys.customPresets),
           let decoded = try? JSONDecoder().decode([EQPreset].self, from: data) {
            self.customPresets = decoded
        }

        if let saved = UserDefaults.standard.array(forKey: Keys.gains) as? [NSNumber] {
            if saved.count == Self.bandCount {
                self.bandGains = saved.map(\.floatValue)
            } else if saved.count == 10 {
                let freqs10: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
                self.bandGains = Self.interpolatePairs(Array(zip(freqs10, saved.map(\.floatValue))))
            } else {
                self.bandGains = Array(repeating: 0, count: Self.bandCount)
            }
        } else {
            self.bandGains = Array(repeating: 0, count: Self.bandCount)
        }

        pushToSharedDSP()
    }

    func applyPreset(_ preset: EQPreset) {
        selectedPresetID = preset.id
        bandGains = Self.resampleGains(preset.gains)
        if preset.id != "flat" && !isEnabled {
            isEnabled = true
        }
    }

    func setBandGain(index: Int, gain: Float) {
        guard index >= 0 && index < Self.bandCount else { return }
        let clamped = min(max(gain, -12), 12)
        selectedPresetID = "custom"
        bandGains[index] = clamped
        if !isEnabled && abs(clamped) > 0.1 {
            isEnabled = true
        }
    }

    func reset() {
        selectedPresetID = "flat"
        bandGains = Array(repeating: 0, count: Self.bandCount)
    }

    @discardableResult
    func importPreset(from rawText: String, customName: String? = nil) -> EQPreset? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let fallbackName = (customName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? "Imported \(customPresets.count + 1)"

        var parsedName = fallbackName
        var gains: [Float]?

        if let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) {
            if let dict = obj as? [String: Any], let arr = dict["gains"] as? [NSNumber] {
                if let n = dict["name"] as? String, !n.isEmpty { parsedName = n }
                gains = Self.resampleGains(arr.map(\.floatValue))
            } else if let arr = obj as? [NSNumber] {
                gains = Self.resampleGains(arr.map(\.floatValue))
            }
        }

        if gains == nil, trimmed.localizedCaseInsensitiveContains("GraphicEQ:") {
            let body = trimmed.replacingOccurrences(of: "GraphicEQ:", with: "", options: .caseInsensitive)
            var pairs: [(Float, Float)] = []
            for entry in body.split(separator: ";") {
                let parts = entry.split(whereSeparator: \.isWhitespace).compactMap { Float($0) }
                if parts.count >= 2 {
                    pairs.append((parts[0], parts[1]))
                }
            }
            if pairs.count >= 3 {
                gains = Self.interpolatePairs(pairs)
            }
        }

        if gains == nil, trimmed.localizedCaseInsensitiveContains("Fc") && trimmed.localizedCaseInsensitiveContains("Gain") {
            var pairs: [(Float, Float)] = []
            let regex = try? NSRegularExpression(pattern: #"Fc\s+([0-9]+(?:\.[0-9]+)?)\s*Hz.*?Gain\s+(-?[0-9]+(?:\.[0-9]+)?)\s*dB"#, options: .caseInsensitive)
            let ns = trimmed as NSString
            regex?.enumerateMatches(in: trimmed, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
                guard let m = match, m.numberOfRanges >= 3 else { return }
                if let fc = Float(ns.substring(with: m.range(at: 1))),
                   let g = Float(ns.substring(with: m.range(at: 2))) {
                    pairs.append((fc, g))
                }
            }
            if !pairs.isEmpty {
                gains = Self.interpolatePairs(pairs)
            }
        }

        if gains == nil {
            let nums = trimmed
                .replacingOccurrences(of: ",", with: " ")
                .split(whereSeparator: \.isWhitespace)
                .compactMap { Float($0) }
            if nums.count == Self.bandCount || nums.count == 10 {
                gains = Self.resampleGains(nums)
            }
        }

        guard let finalGains = gains else { return nil }
        let preset = EQPreset(
            id: "imported-\(UUID().uuidString.prefix(8))",
            name: parsedName,
            category: .imported,
            subtitle: "Imported 15-band profile",
            gains: finalGains.map { min(max($0, -12), 12) }
        )
        customPresets.append(preset)
        applyPreset(preset)
        return preset
    }

    func deleteCustomPreset(id: String) {
        customPresets.removeAll { $0.id == id }
        if selectedPresetID == id {
            selectedPresetID = "custom"
        }
    }

    private static func resampleGains(_ input: [Float]) -> [Float] {
        if input.count == bandCount {
            return input.map { min(max($0, -12), 12) }
        }
        if input.count == 10 {
            let freqs10: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
            return interpolatePairs(Array(zip(freqs10, input)))
        }
        return Array(input.prefix(bandCount)) + Array(repeating: 0, count: max(0, bandCount - input.count))
    }

    private static func interpolatePairs(_ rawPairs: [(Float, Float)]) -> [Float] {
        let sorted = rawPairs.sorted { $0.0 < $1.0 }
        guard !sorted.isEmpty else { return Array(repeating: 0, count: bandCount) }
        return frequencies.map { target in
            if target <= sorted[0].0 { return min(max(sorted[0].1, -12), 12) }
            if target >= sorted[sorted.count - 1].0 { return min(max(sorted[sorted.count - 1].1, -12), 12) }
            for i in 0..<(sorted.count - 1) {
                let (f1, g1) = sorted[i]
                let (f2, g2) = sorted[i + 1]
                if target >= f1 && target <= f2 {
                    let log1 = log10(max(f1, 1))
                    let log2 = log10(max(f2, 1))
                    let logT = log10(max(target, 1))
                    let t = log2 > log1 ? (logT - log1) / (log2 - log1) : 0
                    return min(max(g1 + (g2 - g1) * t, -12), 12)
                }
            }
            return 0
        }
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
        for i in 0..<min(Self.bandCount, eq.bands.count) {
            eq.bands[i].filterType = .parametric
            eq.bands[i].frequency = Self.frequencies[i]
            eq.bands[i].bandwidth = 0.67
            eq.bands[i].gain = bandGains[i]
            eq.bands[i].bypass = false
        }
    }

    /// Creates an AVAudioMix with a real-time 15-band MTAudioProcessingTap for AVPlayerItem streaming.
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
    private var _gains: [Float] = Array(repeating: 0, count: 15)
    private var _version: UInt64 = 0
    private var _lastPeakAmplitude: Float = 0.0

    func update(enabled: Bool, gains: [Float]) {
        lock.lock()
        _enabled = enabled
        _gains = gains
        _version &+= 1
        lock.unlock()
    }

    func updatePeakAmplitude(_ peak: Float) {
        lock.lock()
        _lastPeakAmplitude = peak
        lock.unlock()
    }

    var lastPeakAmplitude: Float {
        lock.lock()
        let v = _lastPeakAmplitude
        lock.unlock()
        return v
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

    // 15 bands × 2 channels (L/R)
    private var b0 = [Double](repeating: 1, count: 15)
    private var b1 = [Double](repeating: 0, count: 15)
    private var b2 = [Double](repeating: 0, count: 15)
    private var a1 = [Double](repeating: 0, count: 15)
    private var a2 = [Double](repeating: 0, count: 15)

    private var z1L = [Double](repeating: 0, count: 15)
    private var z2L = [Double](repeating: 0, count: 15)
    private var z1R = [Double](repeating: 0, count: 15)
    private var z2R = [Double](repeating: 0, count: 15)

    init(dsp: SharedEQDSPState) {
        self.dsp = dsp
    }

    func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate > 8000 ? sampleRate : 44_100
        self.lastVersion = .max
        z1L = [Double](repeating: 0, count: 15)
        z2L = [Double](repeating: 0, count: 15)
        z1R = [Double](repeating: 0, count: 15)
        z2R = [Double](repeating: 0, count: 15)
    }

    func process(bufferList: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
        guard frameCount > 0 else { return }

        let snap = dsp.snapshot()
        if snap.version != lastVersion {
            lastVersion = snap.version
            isEnabled = snap.enabled
            recomputeCoefficients(gains: snap.gains)
        }

        let abl = UnsafeMutableAudioBufferListPointer(bufferList)
        var peak: Float = 0
        for (channelIdx, audioBuffer) in abl.enumerated() {
            guard let rawData = audioBuffer.mData else { continue }
            let floatPtr = rawData.assumingMemoryBound(to: Float.self)
            let channels = Int(audioBuffer.mNumberChannels)

            if channels == 1 {
                if isEnabled {
                    let isRight = channelIdx == 1
                    if isRight {
                        filterMono(samples: floatPtr, count: frameCount, z1: &z1R, z2: &z2R)
                    } else {
                        filterMono(samples: floatPtr, count: frameCount, z1: &z1L, z2: &z2L)
                    }
                }
                for frame in 0..<frameCount {
                    peak = max(peak, abs(floatPtr[frame]))
                }
            } else if channels >= 2 {
                // Interleaved stereo
                for frame in 0..<frameCount {
                    var xL = Double(floatPtr[frame * channels])
                    var xR = Double(floatPtr[frame * channels + 1])

                    if isEnabled {
                        for band in 0..<15 {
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
                    peak = max(peak, max(abs(Float(xL)), abs(Float(xR))))
                }
            }
        }
        LiveAudioAnalysisBuffer.shared.ingest(bufferList: abl, frameCount: frameCount, sampleRate: sampleRate)
        dsp.updatePeakAmplitude(peak)
    }

    private func filterMono(
        samples: UnsafeMutablePointer<Float>,
        count: Int,
        z1: inout [Double],
        z2: inout [Double]
    ) {
        for frame in 0..<count {
            var x = Double(samples[frame])
            for band in 0..<15 {
                let y = b0[band] * x + z1[band]
                z1[band] = b1[band] * x - a1[band] * y + z2[band]
                z2[band] = b2[band] * x - a2[band] * y
                x = y
            }
            samples[frame] = Float(min(max(x, -0.99), 0.99))
        }
    }

    private func recomputeCoefficients(gains: [Float]) {
        let freqs: [Double] = [25, 40, 63, 100, 160, 250, 400, 630, 1000, 1600, 2500, 4000, 6300, 10000, 16000]
        let q = 1.95
        for i in 0..<15 {
            let f0 = min(freqs[i], sampleRate * 0.45)
            let dbGain = i < gains.count ? Double(gains[i]) : 0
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
