import Accelerate
import AVFoundation
import Foundation
import os

// MARK: - Musical Key (Camelot Wheel)

struct SongKey: Codable, Equatable, Hashable, Sendable {
    /// 0 = C, 1 = C#, ..., 11 = B
    let tonic: Int
    let isMinor: Bool

    /// Camelot wheel number (1...12)
    var camelotNumber: Int {
        ((tonic + (isMinor ? 3 : 0)) * 7 + 7) % 12 + 1
    }

    /// e.g. "8A" (A minor) or "8B" (C major)
    var camelotCode: String {
        "\(camelotNumber)\(isMinor ? "A" : "B")"
    }

    /// e.g. "A minor" or "C major"
    var name: String {
        let majorNames = ["C", "D♭", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]
        let minorNames = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "G♯", "A", "B♭", "B"]
        let idx = ((tonic % 12) + 12) % 12
        let root = isMinor ? minorNames[idx] : majorNames[idx]
        return "\(root) \(isMinor ? "minor" : "major")"
    }

    var shortLabel: String {
        "\(camelotCode) · \(name)"
    }

    func isHarmonicMatch(with other: SongKey) -> Bool {
        let steps = abs(camelotNumber - other.camelotNumber)
        let wheelDist = min(steps, 12 - steps)
        if isMinor == other.isMinor {
            return wheelDist <= 1
        }
        return wheelDist == 0
    }

    func clashes(with other: SongKey) -> Bool {
        let steps = abs(camelotNumber - other.camelotNumber)
        let wheelDist = min(steps, 12 - steps)
        return wheelDist > (isMinor == other.isMinor ? 2 : 3)
    }
}

// MARK: - Song Analysis & Mix Plan

struct SongMixAnalysis: Codable, Equatable, Sendable {
    let trackKey: String
    let bpm: Double?
    let bpmConfidence: Double
    let key: SongKey?
    let analyzedAt: Date

    var hasSteadyBeat: Bool {
        bpm != nil && bpmConfidence >= 0.22
    }

    var badgeText: String? {
        var parts: [String] = []
        if let bpm, bpmConfidence >= 0.22 {
            parts.append("\(Int(bpm.rounded())) BPM")
        }
        if let key {
            parts.append(key.camelotCode)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct MixPlan: Equatable, Sendable {
    enum Outcome: Equatable, Sendable {
        case matched(bars: Int)
        case crossfade
        case temposApart
        case noBeat
        case unheard
    }

    let length: TimeInterval
    /// Speed multiplier applied to the incoming song during beat-matched transitions (0.92...1.08).
    let tempoRatio: Double
    let oldBPM: Double?
    let newBPM: Double?
    let oldKey: SongKey?
    let newKey: SongKey?
    let outcome: Outcome
    let isAutomatic: Bool

    static let tempoGlideSeconds: TimeInterval = 6.0

    var isBeatMatched: Bool {
        if case .matched = outcome { return true }
        return false
    }

    var keysClash: Bool {
        guard let oldKey, let newKey else { return false }
        return oldKey.clashes(with: newKey)
    }

    var isHarmonicMatch: Bool {
        guard let oldKey, let newKey else { return false }
        return oldKey.isHarmonicMatch(with: newKey)
    }

    /// Equal-power / S-curve volume pair with Bluetooth anti-clipping headroom cap.
    func volumes(at rawProgress: Double) -> (outgoing: Float, incoming: Float) {
        let clamped = min(max(rawProgress, 0.0), 1.0)
        let shaped = isAutomatic
            ? (clamped * clamped * (3.0 - 2.0 * clamped))
            : clamped
        let angle = Float(shaped * (.pi / 2.0))
        var outGain = cos(angle)
        var inGain = sin(angle)

        // Prevent dual-track sum from exceeding full scale and crackling over Bluetooth
        let combined = outGain + inGain
        if combined > 1.05 {
            let cap = 1.05 / combined
            outGain *= cap
            inGain *= cap
        }
        return (outGain, inGain)
    }

    /// Instantaneous playback rate of the incoming song during and right after the transition.
    func incomingRate(at elapsed: TimeInterval, baseRate: Double) -> Double {
        guard isBeatMatched, abs(tempoRatio - 1.0) > 0.002 else { return baseRate }
        if elapsed <= length {
            return baseRate * tempoRatio
        }
        let glideProgress = min(max((elapsed - length) / Self.tempoGlideSeconds, 0.0), 1.0)
        let smooth = glideProgress * glideProgress * (3.0 - 2.0 * glideProgress)
        let currentMultiplier = tempoRatio + (1.0 - tempoRatio) * smooth
        return baseRate * currentMultiplier
    }

    /// Displays the live tempo of the incoming song during the transition & glide.
    func incomingDisplayedBPM(at elapsed: TimeInterval) -> Double? {
        guard let newBPM else { return nil }
        guard isBeatMatched else { return newBPM }
        let ratio = incomingRate(at: elapsed, baseRate: 1.0)
        return newBPM * ratio
    }
}

struct ActiveMixStatus: Equatable, Sendable {
    let plan: MixPlan
    let outgoing: Track
    let incoming: Track
    let startedAt: Date
    var isRunning: Bool

    func elapsed(at date: Date) -> TimeInterval {
        max(0, date.timeIntervalSince(startedAt))
    }
}

// MARK: - Real-Time Audio Analysis Ring Buffer (Zero Allocation on Audio Thread)

final class LiveAudioAnalysisBuffer: @unchecked Sendable {
    static let shared = LiveAudioAnalysisBuffer()

    private let capacity = 132_300 // ~12 seconds at 11,025 Hz
    private var samples: [Float]
    private var written: Int = 0
    private var effectiveSampleRate: Double = 11_025
    private var frameCounter: Int = 0
    private var lock = os_unfair_lock_s()

    private init() {
        self.samples = Array(repeating: 0, count: capacity)
    }

    func reset() {
        os_unfair_lock_lock(&lock)
        written = 0
        frameCounter = 0
        os_unfair_lock_unlock(&lock)
    }

    /// Called from the real-time `MTAudioProcessingTap` render thread. Uses `trylock` so it never blocks audio.
    func ingest(bufferList: UnsafeMutableAudioBufferListPointer, frameCount: Int, sampleRate: Double) {
        guard frameCount > 0, sampleRate > 8_000 else { return }
        guard os_unfair_lock_trylock(&lock) else { return }
        defer { os_unfair_lock_unlock(&lock) }

        if written >= capacity { return }

        let decimation = max(1, Int((sampleRate / 11_025.0).rounded()))
        effectiveSampleRate = sampleRate / Double(decimation)

        guard let firstBuffer = bufferList.first, let rawData = firstBuffer.mData else { return }
        let channels = Int(firstBuffer.mNumberChannels)
        let ptr0 = rawData.assumingMemoryBound(to: Float.self)

        var ptr1: UnsafeMutablePointer<Float>?
        if bufferList.count >= 2, channels == 1, let raw1 = bufferList[1].mData {
            ptr1 = raw1.assumingMemoryBound(to: Float.self)
        }

        var idx = written
        var fc = frameCounter
        for frame in 0..<frameCount {
            if fc % decimation == 0 {
                if idx >= capacity { break }
                let mono: Float
                if channels >= 2 {
                    mono = 0.5 * (ptr0[frame * channels] + ptr0[frame * channels + 1])
                } else if let ptr1 {
                    mono = 0.5 * (ptr0[frame] + ptr1[frame])
                } else {
                    mono = ptr0[frame]
                }
                samples[idx] = mono
                idx += 1
            }
            fc &+= 1
        }
        written = idx
        frameCounter = fc
    }

    func snapshot(minimumSeconds: Double = 7.0) -> (samples: [Float], sampleRate: Double)? {
        os_unfair_lock_lock(&lock)
        let count = written
        let sr = effectiveSampleRate
        guard count > 0, Double(count) >= minimumSeconds * sr else {
            os_unfair_lock_unlock(&lock)
            return nil
        }
        let copy = Array(samples[0..<count])
        os_unfair_lock_unlock(&lock)
        return (copy, sr)
    }
}

// MARK: - Accelerate BPM & Camelot Key Analyzer

actor AutomixAnalyzer {
    static let shared = AutomixAnalyzer()

    private var cache: [String: SongMixAnalysis] = [:]
    private var loadedFromDisk = false
    private let cacheURL: URL

    /// Krumhansl-Schmuckler major & minor key profiles (C through B)
    private static let majorProfile: [Double] = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
    private static let minorProfile: [Double] = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL.temporaryDirectory
        let dir = appSupport.appendingPathComponent("SurMusic", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.cacheURL = dir.appendingPathComponent("mix_analysis_cache.json")
    }

    static func trackKey(for track: Track) -> String {
        track.videoId ?? track.id.uuidString
    }

    private func ensureLoaded() {
        guard !loadedFromDisk else { return }
        loadedFromDisk = true
        guard let data = try? Data(contentsOf: cacheURL),
              let decoded = try? JSONDecoder().decode([String: SongMixAnalysis].self, from: data) else {
            return
        }
        cache = decoded
    }

    private func persistCache() {
        if cache.count > 500 {
            let sorted = cache.values.sorted { $0.analyzedAt > $1.analyzedAt }
            cache = Dictionary(uniqueKeysWithValues: sorted.prefix(400).map { ($0.trackKey, $0) })
        }
        if let data = try? JSONEncoder().encode(cache) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    func cachedAnalysis(for track: Track) -> SongMixAnalysis? {
        ensureLoaded()
        return cache[Self.trackKey(for: track)]
    }

    func analyzeLiveBuffer(for track: Track) -> SongMixAnalysis? {
        ensureLoaded()
        let key = Self.trackKey(for: track)
        if let existing = cache[key] {
            return existing
        }
        guard let snap = LiveAudioAnalysisBuffer.shared.snapshot(minimumSeconds: 7.0) else {
            return nil
        }
        guard let result = Self.analyzePCM(samples: snap.samples, sampleRate: snap.sampleRate, trackKey: key) else {
            return nil
        }
        cache[key] = result
        persistCache()
        return result
    }

    func analyzeLocalFile(url: URL, for track: Track) async -> SongMixAnalysis? {
        ensureLoaded()
        let key = Self.trackKey(for: track)
        if let existing = cache[key] {
            return existing
        }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let pcm = try? await Self.decodeMonoPCM(url: url, maxSeconds: 22.0) else {
            return nil
        }
        guard let result = Self.analyzePCM(samples: pcm.samples, sampleRate: pcm.sampleRate, trackKey: key) else {
            return nil
        }
        cache[key] = result
        persistCache()
        return result
    }

    // MARK: - Mix Planner

    func planMix(
        from oldTrack: Track,
        oldDuration: TimeInterval,
        to newTrack: Track,
        newDuration: TimeInterval,
        automix: Bool,
        configuredFade: TimeInterval
    ) -> MixPlan {
        ensureLoaded()
        let oldAnalysis = cache[Self.trackKey(for: oldTrack)]
        let newAnalysis = cache[Self.trackKey(for: newTrack)]
        let baseFade = automix ? max(configuredFade, 6.0) : configuredFade
        let clampedPlain = min(baseFade, max(2.0, oldDuration / 3.0), newDuration > 10 ? newDuration / 3.0 : baseFade)

        guard automix else {
            return MixPlan(
                length: clampedPlain,
                tempoRatio: 1.0,
                oldBPM: oldAnalysis?.bpm,
                newBPM: newAnalysis?.bpm,
                oldKey: oldAnalysis?.key,
                newKey: newAnalysis?.key,
                outcome: .crossfade,
                isAutomatic: false
            )
        }

        guard let oldA = oldAnalysis, let newA = newAnalysis else {
            return MixPlan(
                length: clampedPlain,
                tempoRatio: 1.0,
                oldBPM: oldAnalysis?.bpm,
                newBPM: newAnalysis?.bpm,
                oldKey: oldAnalysis?.key,
                newKey: newAnalysis?.key,
                outcome: .unheard,
                isAutomatic: true
            )
        }

        guard let oldBPM = oldA.bpm, oldA.hasSteadyBeat,
              let newBPM = newA.bpm, newA.hasSteadyBeat else {
            return MixPlan(
                length: clampedPlain,
                tempoRatio: 1.0,
                oldBPM: oldA.bpm,
                newBPM: newA.bpm,
                oldKey: oldA.key,
                newKey: newA.key,
                outcome: .noBeat,
                isAutomatic: true
            )
        }

        // Half/double-time-aware tempo ratio
        let ratio = [0.5, 1.0, 2.0]
            .map { oldBPM / (newBPM * $0) }
            .min { abs($0 - 1.0) < abs($1 - 1.0) } ?? 1.0

        // Beat-match when tempos are within ±8%
        guard abs(ratio - 1.0) <= 0.08 else {
            let keyClash = (oldA.key != nil && newA.key != nil) ? oldA.key!.clashes(with: newA.key!) : false
            return MixPlan(
                length: keyClash ? min(clampedPlain, 4.5) : clampedPlain,
                tempoRatio: 1.0,
                oldBPM: oldBPM,
                newBPM: newBPM,
                oldKey: oldA.key,
                newKey: newA.key,
                outcome: .temposApart,
                isAutomatic: true
            )
        }

        let barSeconds = 240.0 / oldBPM
        let keyClash = (oldA.key != nil && newA.key != nil) ? oldA.key!.clashes(with: newA.key!) : false
        let bars = (keyClash || 8.0 * barSeconds > 18.0) ? 4 : 8
        let barAlignedLength = min(Double(bars) * barSeconds, max(3.5, oldDuration / 3.0))

        return MixPlan(
            length: barAlignedLength,
            tempoRatio: min(max(ratio, 0.92), 1.08),
            oldBPM: oldBPM,
            newBPM: newBPM,
            oldKey: oldA.key,
            newKey: newA.key,
            outcome: .matched(bars: bars),
            isAutomatic: true
        )
    }

    // MARK: - Core DSP (Accelerate vDSP)

    private static func decodeMonoPCM(url: URL, maxSeconds: Double) async throws -> (samples: [Float], sampleRate: Double) {
        let targetRate: Double = 11_025
        let asset = AVURLAsset(url: url)
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        guard let audioTrack = try await asset.loadTracks(withMediaType: .audio).first else {
            throw NSError(domain: "AutomixAnalyzer", code: 1)
        }

        let reader = try AVAssetReader(asset: asset)
        let startSec = duration > 45 ? min(20.0, duration * 0.25) : 0.0
        let spanSec = duration > 0 ? min(maxSeconds, max(4.0, duration - startSec)) : maxSeconds
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: startSec, preferredTimescale: 44_100),
            duration: CMTime(seconds: spanSec, preferredTimescale: 44_100)
        )

        let output = AVAssetReaderTrackOutput(
            track: audioTrack,
            outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: targetRate,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
        )
        guard reader.canAdd(output) else { throw NSError(domain: "AutomixAnalyzer", code: 2) }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? NSError(domain: "AutomixAnalyzer", code: 3) }

        var pcm: [Float] = []
        pcm.reserveCapacity(Int(spanSec * targetRate))
        while let sampleBuffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            var length = 0
            var dataPointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)
            if status == kCMBlockBufferNoErr, let ptr = dataPointer, length >= 4 {
                let floatCount = length / MemoryLayout<Float>.size
                ptr.withMemoryRebound(to: Float.self, capacity: floatCount) { floatPtr in
                    pcm.append(contentsOf: UnsafeBufferPointer(start: floatPtr, count: floatCount))
                }
            }
        }
        return (pcm, targetRate)
    }

    private static func analyzePCM(samples: [Float], sampleRate: Double, trackKey: String) -> SongMixAnalysis? {
        guard samples.count > Int(sampleRate * 5.0) else { return nil }
        var peak: Float = 0
        vDSP_maxmgv(samples, 1, &peak, vDSP_Length(samples.count))
        guard peak > 0.005 else { return nil }

        let (bpm, confidence) = estimateBPM(samples: samples, sampleRate: sampleRate)
        let key = estimateKey(samples: samples, sampleRate: sampleRate)

        return SongMixAnalysis(
            trackKey: trackKey,
            bpm: bpm,
            bpmConfidence: confidence,
            key: key,
            analyzedAt: Date()
        )
    }

    private static func estimateBPM(samples: [Float], sampleRate: Double) -> (Double?, Double) {
        let hopSize = 256
        let windowSize = 512
        let frameCount = max(0, (samples.count - windowSize) / hopSize)
        guard frameCount > 60 else { return (nil, 0) }

        // Compute short-time RMS energy envelope via vDSP
        var energies = [Float](repeating: 0, count: frameCount)
        samples.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            for i in 0..<frameCount {
                var rms: Float = 0
                vDSP_rmsqv(base.advanced(by: i * hopSize), 1, &rms, vDSP_Length(windowSize))
                energies[i] = rms
            }
        }

        // Half-wave rectified onset flux
        var flux = [Float](repeating: 0, count: frameCount)
        for i in 1..<frameCount {
            flux[i] = max(0, energies[i] - energies[i - 1])
        }

        // Zero-mean flux for clean autocorrelation
        var mean: Float = 0
        vDSP_meanv(flux, 1, &mean, vDSP_Length(frameCount))
        var negMean = -mean
        vDSP_vsadd(flux, 1, &negMean, &flux, 1, vDSP_Length(frameCount))

        var zeroLagEnergy: Float = 0
        vDSP_dotpr(flux, 1, flux, 1, &zeroLagEnergy, vDSP_Length(frameCount))
        guard zeroLagEnergy > 1e-6 else { return (nil, 0) }

        let frameRate = sampleRate / Double(hopSize)
        let minLag = max(2, Int((frameRate * 60.0 / 172.0).rounded(.down)))
        let maxLag = min(frameCount / 2, Int((frameRate * 60.0 / 68.0).rounded(.up)))
        guard maxLag > minLag + 2 else { return (nil, 0) }

        var rawCorr = [Double](repeating: 0, count: maxLag + 1)
        var bestLag = minLag
        var bestWeightedScore = -Double.infinity

        flux.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            for lag in minLag...maxLag {
                let n = frameCount - lag
                var dot: Float = 0
                vDSP_dotpr(base, 1, base.advanced(by: lag), 1, &dot, vDSP_Length(n))
                let normalized = Double(dot) / (Double(zeroLagEnergy) * (Double(n) / Double(frameCount)))
                rawCorr[lag] = normalized

                // Perceptual tempo prior centered around ~118 BPM to reduce octave/double-time errors
                let candidateBPM = 60.0 * frameRate / Double(lag)
                let logDist = log2(candidateBPM / 118.0)
                let prior = exp(-0.5 * (logDist / 0.65) * (logDist / 0.65))
                let score = normalized * (0.72 + 0.28 * prior)
                if score > bestWeightedScore {
                    bestWeightedScore = score
                    bestLag = lag
                }
            }
        }

        let confidence = max(0.0, min(1.0, rawCorr[bestLag]))
        guard confidence >= 0.14 else { return (nil, confidence) }

        // Parabolic interpolation around bestLag
        var refinedLag = Double(bestLag)
        if bestLag > minLag && bestLag < maxLag {
            let y0 = rawCorr[bestLag - 1]
            let y1 = rawCorr[bestLag]
            let y2 = rawCorr[bestLag + 1]
            let denom = y0 - 2.0 * y1 + y2
            if abs(denom) > 1e-9 {
                let delta = 0.5 * (y0 - y2) / denom
                if abs(delta) <= 1.0 {
                    refinedLag += delta
                }
            }
        }

        let bpm = (60.0 * frameRate / refinedLag * 10.0).rounded() / 10.0
        return (bpm, confidence)
    }

    private static func estimateKey(samples: [Float], sampleRate: Double) -> SongKey? {
        let frameSize = 4096
        let step = max(frameSize, samples.count / 18)
        guard samples.count >= frameSize else { return nil }

        var window = [Float](repeating: 0, count: frameSize)
        vDSP_hann_window(&window, vDSP_Length(frameSize), Int32(vDSP_HANN_NORM))

        // 12 pitch classes (C = 0 ... B = 11) summed across octaves 2, 3, and 4
        var chroma = [Double](repeating: 0, count: 12)
        var windowed = [Float](repeating: 0, count: frameSize)

        var offset = 0
        while offset + frameSize <= samples.count {
            samples.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return }
                vDSP_vmul(base.advanced(by: offset), 1, window, 1, &windowed, 1, vDSP_Length(frameSize))
            }

            for pitchClass in 0..<12 {
                var pcEnergy = 0.0
                for octave in 2...4 {
                    let midiNote = (octave + 1) * 12 + pitchClass
                    let freq = 440.0 * pow(2.0, Double(midiNote - 69) / 12.0)
                    guard freq < sampleRate * 0.45 else { continue }
                    pcEnergy += goertzelPower(samples: windowed, frequency: freq, sampleRate: sampleRate)
                }
                chroma[pitchClass] += sqrt(max(0, pcEnergy))
            }
            offset += step
        }

        let total = chroma.reduce(0, +)
        guard total > 1e-6 else { return nil }
        chroma = chroma.map { $0 / total }

        var bestTonic = 0
        var bestIsMinor = false
        var bestCorr = -Double.infinity

        for tonic in 0..<12 {
            let rotated = (0..<12).map { chroma[($0 + tonic) % 12] }
            let majCorr = pearsonCorrelation(rotated, majorProfile)
            if majCorr > bestCorr {
                bestCorr = majCorr
                bestTonic = tonic
                bestIsMinor = false
            }
            let minCorr = pearsonCorrelation(rotated, minorProfile)
            if minCorr > bestCorr {
                bestCorr = minCorr
                bestTonic = tonic
                bestIsMinor = true
            }
        }

        guard bestCorr > 0.25 else { return nil }
        return SongKey(tonic: bestTonic, isMinor: bestIsMinor)
    }

    private static func goertzelPower(samples: [Float], frequency: Double, sampleRate: Double) -> Double {
        let omega = 2.0 * Double.pi * frequency / sampleRate
        let coeff = 2.0 * cos(omega)
        var sPrev = 0.0
        var sPrev2 = 0.0
        for sample in samples {
            let s = Double(sample) + coeff * sPrev - sPrev2
            sPrev2 = sPrev
            sPrev = s
        }
        return sPrev2 * sPrev2 + sPrev * sPrev - coeff * sPrev * sPrev2
    }

    private static func pearsonCorrelation(_ x: [Double], _ y: [Double]) -> Double {
        let n = Double(x.count)
        guard n > 0, x.count == y.count else { return 0 }
        let meanX = x.reduce(0, +) / n
        let meanY = y.reduce(0, +) / n
        var num = 0.0
        var denX = 0.0
        var denY = 0.0
        for i in 0..<x.count {
            let dx = x[i] - meanX
            let dy = y[i] - meanY
            num += dx * dy
            denX += dx * dx
            denY += dy * dy
        }
        let denom = sqrt(denX * denY)
        return denom > 1e-12 ? (num / denom) : 0
    }
}
