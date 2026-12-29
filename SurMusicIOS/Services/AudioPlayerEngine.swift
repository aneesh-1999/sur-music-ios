import Foundation
import AVFoundation
import MediaPlayer
import AudioToolbox
import Observation
import UIKit

/// Manages iOS AVAudioSession background playback, interruption/route callbacks,
/// and mirrors iPhone hardware output volume without requiring CoreAudio.
@MainActor
private final class MacSystemAudioController {
    var onExternalVolumeChange: ((Float, Bool) -> Void)?
    var onInterruptionBegan: (() -> Void)?
    var onInterruptionEndedShouldResume: (() -> Void)?
    var onHeadphonesDisconnected: (() -> Void)?

    private var volumeObservation: NSKeyValueObservation?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?

    init() {
        configureAudioSession()
        installObservers()
    }

    var isSupported: Bool { false }

    func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
    }

    func currentVolume() -> Float {
        let v = AVAudioSession.sharedInstance().outputVolume
        return v > 0 ? min(max(v, 0), 1) : 0.85
    }

    func currentMute() -> Bool {
        AVAudioSession.sharedInstance().outputVolume <= 0.001
    }

    @discardableResult
    func setSystemVolume(_ value: Float) -> Bool {
        false
    }

    @discardableResult
    func setSystemMute(_ muted: Bool) -> Bool {
        false
    }

    private func installObservers() {
        let session = AVAudioSession.sharedInstance()
        volumeObservation = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            let newVol = change.newValue ?? 0.85
            Task { @MainActor [weak self] in
                self?.onExternalVolumeChange?(newVol, newVol <= 0.001)
            }
        }

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
            Task { @MainActor [weak self] in
                switch type {
                case .began:
                    self?.onInterruptionBegan?()
                case .ended:
                    let optionsRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
                    if options.contains(.shouldResume) {
                        self?.onInterruptionEndedShouldResume?()
                    }
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let reasonRaw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw),
                  reason == .oldDeviceUnavailable else { return }
            Task { @MainActor [weak self] in
                self?.onHeadphonesDisconnected?()
            }
        }
    }
}

/// Manages local (AVAudioPlayer) and online LastWave/InnerTube (AVPlayer) audio playback,
/// queue state, scrubbing, and macOS Now Playing / Media Keys integration.
@MainActor
@Observable
final class AudioPlayerEngine: NSObject, AVAudioPlayerDelegate {
    private(set) var currentTrack: Track?
    private(set) var isPlaying: Bool = false
    private(set) var isLoadingStream: Bool = false
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0

    var volume: Float = 0.85 {
        didSet {
            let clamped = min(max(volume, 0), 1)
            if volume != clamped { volume = clamped }
            guard !isSyncingSystemAudio else { return }
            if systemAudio.setSystemVolume(volume) {
                audioPlayer?.volume = isMuted ? 0 : 1.0
                avPlayer?.volume = isMuted ? 0 : 1.0
            } else if !isMuted {
                audioPlayer?.volume = volume
                avPlayer?.volume = volume
            }
        }
    }

    var isMuted: Bool = false {
        didSet {
            guard !isSyncingSystemAudio else { return }
            if systemAudio.setSystemMute(isMuted) {
                audioPlayer?.volume = isMuted ? 0 : 1.0
                avPlayer?.volume = isMuted ? 0 : 1.0
            } else {
                let effective = isMuted ? 0 : volume
                audioPlayer?.volume = effective
                avPlayer?.volume = effective
            }
        }
    }

    private let systemAudio = MacSystemAudioController()
    private var isSyncingSystemAudio = false

    var isShuffled: Bool = false
    var repeatMode: RepeatMode = .off
    var autoPlayRelated: Bool = true

    var playbackRate: Float = 1.0 {
        didSet {
            let clamped = min(max(playbackRate, 0.5), 2.0)
            if playbackRate != clamped { playbackRate = clamped }
            audioPlayer?.enableRate = true
            audioPlayer?.rate = playbackRate
            localTimePitchPlayer?.rate = playbackRate
            if isPlaying, let avPlayer {
                avPlayer.rate = playbackRate
            }
            updateNowPlayingInfo()
        }
    }

    /// Independent pitch shift in semitones (-12...+12) applied via AVAudioUnitTimePitch for local/downloaded tracks.
    var pitchSemitones: Float = 0.0 {
        didSet {
            let clamped = min(max(pitchSemitones, -12), 12)
            if pitchSemitones != clamped { pitchSemitones = clamped }
            localTimePitchPlayer?.pitchSemitones = clamped
            if abs(clamped) > 0.05, localTimePitchPlayer == nil, let track = currentTrack,
               let fileURL = audioPlayer?.url {
                let pos = audioPlayer?.currentTime ?? currentTime
                let wasPlaying = isPlaying
                audioPlayer?.stop()
                audioPlayer = nil
                startLocalPlayback(of: track, fileURL: fileURL, initialSeekTime: pos, autoPlay: wasPlaying)
            }
        }
    }

    private(set) var sleepTimerRemaining: TimeInterval?
    var stopAfterCurrentTrack: Bool = false
    private(set) var currentTrackAnalysis: SongMixAnalysis?
    private(set) var activeMix: ActiveMixStatus?

    private(set) var upNext: [Track] = []
    private(set) var contextTracks: [Track] = []
    private(set) var history: [Track] = []

    var onTrackPlayed: ((Track) -> Void)?
    var onPlaybackError: ((String) -> Void)?

    // Local playback
    private var audioPlayer: AVAudioPlayer?
    private var localTimePitchPlayer: LocalTimePitchPlayer?
    private var progressTimer: Timer?
    private var sleepTimer: Timer?
    private var sleepTimerEndDate: Date?

    // Online streaming playback
    private var avPlayer: AVPlayer?
    private var avTimeObserver: Any?
    private var avEndObserver: NSObjectProtocol?
    private var avStatusObserver: NSKeyValueObservation?
    private var streamResolveTask: Task<Void, Never>?
    private var relatedFetchTask: Task<Void, Never>?
    private struct PreloadedStream {
        let item: AVPlayerItem
        let duration: TimeInterval
    }
    private var inflightPreloadTasks: [String: Task<PreloadedStream?, Never>] = [:]
    private var preloadedItems: [String: PreloadedStream] = [:]
    private var preloadedInsertionOrder: [String] = []

    // Crossfade state
    private var outgoingAVPlayer: AVPlayer?
    private var outgoingAudioPlayer: AVAudioPlayer?
    private var crossfadeTask: Task<Void, Never>?
    private var mixAnalysisTask: Task<Void, Never>?
    private var plannedNextMix: (pairKey: String, plan: MixPlan)?

    // Remote artwork cache for Lock Screen / Dynamic Island / Apple Watch
    private var nowPlayingArtworkCache: [URL: UIImage] = [:]
    private var artworkFetchURL: URL?
    private var artworkFetchTask: Task<Void, Never>?
    private var isCrossfadeTriggeredForCurrentTrack: Bool = false
    private var incomingFadeMultiplier: Float = 1.0
    private var currentLoudnessMultiplier: Float = 1.0

    private var targetPlayerVolume: Float {
        let base: Float = isMuted ? 0 : (systemAudio.isSupported ? 1.0 : volume)
        return base * currentLoudnessMultiplier
    }

    private func applyLoudnessNormalization(forVideoId videoId: String?) async {
        guard AppPreferences.shared.normalizeVolume,
              let videoId,
              let db = await LastWaveOnlineService.shared.loudnessDb(for: videoId) else {
            currentLoudnessMultiplier = 1.0
            return
        }
        let linear = Float(pow(10.0, -db / 20.0))
        currentLoudnessMultiplier = min(max(linear, 0.35), 1.25)
        let vol = targetPlayerVolume * incomingFadeMultiplier
        avPlayer?.volume = vol
    }

    private var isScrubbing: Bool = false
    private var isSeeking: Bool = false
    private var lastPlaybackClockDate: Date = Date()
    private var pendingResumeTime: TimeInterval = 0
    private var pendingResumeTrackKey: String = ""
    private var lastSavedPositionTick: Int = -1
    private var terminateObserver: NSObjectProtocol?

    /// Smooth 60fps-interpolated playback position without triggering @Observable redraws.
    var livePlaybackTime: TimeInterval {
        guard isPlaying, !isScrubbing else { return currentTime }
        let elapsed = max(0, Date().timeIntervalSince(lastPlaybackClockDate))
        return min(duration > 0 ? duration : .infinity, currentTime + elapsed * Double(playbackRate))
    }

    override init() {
        super.init()
        setupRemoteCommands()
        systemAudio.onInterruptionBegan = { [weak self] in
            guard let self, self.isPlaying else { return }
            self.togglePlayPause()
        }
        systemAudio.onInterruptionEndedShouldResume = { [weak self] in
            guard let self, self.currentTrack != nil, !self.isPlaying else { return }
            self.togglePlayPause()
        }
        systemAudio.onHeadphonesDisconnected = { [weak self] in
            guard let self, self.isPlaying else { return }
            self.togglePlayPause()
        }
        terminateObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                AppPreferences.shared.savePlaybackPosition(track: self.currentTrack, time: self.livePlaybackTime)
            }
        }
        if systemAudio.isSupported {
            isSyncingSystemAudio = true
            self.volume = systemAudio.currentVolume()
            self.isMuted = systemAudio.currentMute()
            isSyncingSystemAudio = false
        }
        systemAudio.onExternalVolumeChange = { [weak self] newVol, newMute in
            guard let self else { return }
            self.isSyncingSystemAudio = true
            self.volume = newVol
            self.isMuted = newMute
            self.isSyncingSystemAudio = false
            if self.systemAudio.isSupported {
                self.audioPlayer?.volume = newMute ? 0 : 1.0
                self.avPlayer?.volume = newMute ? 0 : 1.0
            }
        }
    }

    // MARK: - Playback Controls

    func play(track: Track, in context: [Track] = []) {
        if let current = currentTrack, current.id != track.id {
            history.append(current)
            if history.count > 100 {
                history.removeFirst()
            }
        }

        if !context.isEmpty {
            contextTracks = context
            if let idx = context.firstIndex(where: { $0.id == track.id }) {
                let remaining = Array(context.dropFirst(idx + 1))
                upNext = isShuffled ? remaining.shuffled() : remaining
            } else {
                upNext = []
            }
        }

        startPlayback(of: track)

        if autoPlayRelated, track.isOnline, upNext.count < 3 {
            prefetchRelatedTracks(for: track)
        }
    }

    private func prefetchRelatedTracks(for track: Track) {
        guard let videoId = track.videoId else { return }
        relatedFetchTask?.cancel()
        relatedFetchTask = Task { [weak self] in
            let related = await LastWaveOnlineService.shared.fetchRelatedTracks(
                videoId: videoId,
                artist: track.artist,
                title: track.title
            )
            guard !Task.isCancelled, let self, self.currentTrack?.videoId == videoId else { return }
            let recentHistoryIDs = Set(self.history.suffix(15).compactMap(\.videoId))
            let existingIDs = Set(self.upNext.compactMap(\.videoId) + [videoId]).union(recentHistoryIDs)
            let fresh = related.filter {
                guard let vid = $0.videoId else { return false }
                return !existingIDs.contains(vid)
            }
            if !fresh.isEmpty {
                self.upNext.append(contentsOf: fresh)
                self.prewarmUpcomingTracks()
            }
        }
    }

    func playAll(tracks: [Track], shuffled: Bool = false) {
        guard !tracks.isEmpty else { return }
        isShuffled = shuffled
        let ordered = shuffled ? tracks.shuffled() : tracks
        guard let first = ordered.first else { return }
        contextTracks = tracks
        upNext = Array(ordered.dropFirst())
        startPlayback(of: first)
    }

    /// Restores the last played track and timeline position into the bottom Now Playing bar on app launch.
    func restoreLastPlayedTrack(_ track: Track) {
        guard currentTrack == nil else { return }
        let savedTime = AppPreferences.shared.savedPlaybackTime(for: track)
        let clampedSaved = (track.duration > 0 && savedTime < track.duration - 2) ? savedTime : (track.duration == 0 ? savedTime : 0)
        currentTrack = track
        duration = track.duration
        currentTime = clampedSaved
        pendingResumeTime = clampedSaved
        pendingResumeTrackKey = AppPreferences.shared.playbackKey(for: track)
        isPlaying = false
        updateNowPlayingInfo()
    }

    func togglePlayPause() {
        if let avPlayer {
            if isPlaying {
                avPlayer.pause()
                isPlaying = false
                AppPreferences.shared.savePlaybackPosition(track: currentTrack, time: livePlaybackTime)
            } else {
                avPlayer.playImmediately(atRate: playbackRate)
                isPlaying = true
            }
            updateNowPlayingInfo()
            return
        }

        if let lp = localTimePitchPlayer {
            if lp.isPlaying {
                lp.pause()
                isPlaying = false
                stopTimer()
                AppPreferences.shared.savePlaybackPosition(track: currentTrack, time: livePlaybackTime)
            } else {
                try? lp.play()
                isPlaying = true
                startTimer()
            }
            updateNowPlayingInfo()
            return
        }

        guard let player = audioPlayer else {
            if let track = currentTrack {
                startPlayback(of: track)
            }
            return
        }

        if player.isPlaying {
            player.pause()
            isPlaying = false
            stopTimer()
        } else {
            player.enableRate = true
            player.rate = playbackRate
            player.play()
            isPlaying = true
            startTimer()
        }
        updateNowPlayingInfo()
    }

    func playNext() {
        if repeatMode == .one, let current = currentTrack {
            startPlayback(of: current)
            return
        }

        if let next = upNext.first {
            upNext.removeFirst()
            if let current = currentTrack {
                history.append(current)
            }
            startPlayback(of: next)
            if autoPlayRelated, next.isOnline, upNext.count < 3 {
                prefetchRelatedTracks(for: next)
            }
            return
        }

        if repeatMode == .all, !contextTracks.isEmpty {
            let ordered = isShuffled ? contextTracks.shuffled() : contextTracks
            if let first = ordered.first {
                upNext = Array(ordered.dropFirst())
                if let current = currentTrack {
                    history.append(current)
                }
                startPlayback(of: first)
                return
            }
        }

        // Autoplay related songs if playing an online track and queue ran out
        if autoPlayRelated, let current = currentTrack, let vid = current.videoId {
            isLoadingStream = true
            let pendingRadio = relatedFetchTask
            Task { [weak self] in
                if let pendingRadio {
                    await pendingRadio.value
                }
                guard let self else { return }
                if let next = self.upNext.first {
                    self.upNext.removeFirst()
                    self.history.append(current)
                    self.startPlayback(of: next)
                    if self.autoPlayRelated, next.isOnline, self.upNext.count < 3 {
                        self.prefetchRelatedTracks(for: next)
                    }
                    return
                }
                let related = await LastWaveOnlineService.shared.fetchRelatedTracks(
                    videoId: vid,
                    artist: current.artist,
                    title: current.title
                )
                if let first = related.first {
                    self.history.append(current)
                    self.upNext = Array(related.dropFirst())
                    self.startPlayback(of: first)
                } else {
                    self.stopPlayback()
                }
            }
            return
        }

        stopPlayback()
    }

    func playPrevious() {
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }

        if let previous = history.popLast() {
            if let current = currentTrack {
                upNext.insert(current, at: 0)
            }
            startPlayback(of: previous)
        } else {
            seek(to: 0)
        }
    }

    func toggleShuffle() {
        isShuffled.toggle()
        if isShuffled {
            upNext.shuffle()
        } else if let current = currentTrack,
                  let idx = contextTracks.firstIndex(where: { $0.id == current.id }) {
            upNext = Array(contextTracks.dropFirst(idx + 1))
        }
        prewarmUpcomingTracks()
    }

    func cycleRepeatMode() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    func beginScrubbing() {
        isScrubbing = true
    }

    func endScrubbing(at time: TimeInterval) {
        isScrubbing = false
        seek(to: time)
    }

    func seek(to time: TimeInterval) {
        let clamped = min(max(time, 0), duration)
        currentTime = clamped
        lastPlaybackClockDate = Date()
        audioPlayer?.currentTime = clamped
        localTimePitchPlayer?.seek(to: clamped)
        updateNowPlayingInfo()

        if let avPlayer {
            isSeeking = true
            let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
            let tol = CMTime(seconds: 0.1, preferredTimescale: 600)
            avPlayer.seek(to: cmTime, toleranceBefore: tol, toleranceAfter: tol) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isSeeking = false
                    self.lastPlaybackClockDate = Date()
                }
            }
        } else {
            isSeeking = false
        }
    }

    // MARK: - Sleep Timer

    var isSleepTimerActive: Bool {
        sleepTimerRemaining != nil || stopAfterCurrentTrack
    }

    var sleepTimerFormattedRemaining: String? {
        if stopAfterCurrentTrack {
            return "End of Track"
        }
        guard let remaining = sleepTimerRemaining else { return nil }
        let total = max(0, Int(ceil(remaining)))
        let hours = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%d:%02d", mins, secs)
    }

    func setSleepTimer(minutes: Int?) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepTimerEndDate = nil
        stopAfterCurrentTrack = false

        guard let minutes, minutes > 0 else {
            sleepTimerRemaining = nil
            return
        }

        let endDate = Date().addingTimeInterval(TimeInterval(minutes * 60))
        startSleepTimer(until: endDate)
    }

    func addSleepTimerMinutes(_ extraMinutes: Int) {
        guard extraMinutes > 0 else { return }
        stopAfterCurrentTrack = false
        let baseDate = sleepTimerEndDate ?? Date()
        startSleepTimer(until: baseDate.addingTimeInterval(TimeInterval(extraMinutes * 60)))
    }

    private func startSleepTimer(until endDate: Date) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepTimerEndDate = endDate
        sleepTimerRemaining = max(0, endDate.timeIntervalSinceNow)

        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let targetEnd = self.sleepTimerEndDate else { return }
                let remaining = targetEnd.timeIntervalSinceNow
                if remaining <= 0 {
                    self.sleepTimer?.invalidate()
                    self.sleepTimer = nil
                    self.sleepTimerEndDate = nil
                    self.sleepTimerRemaining = nil
                    if self.isPlaying {
                        self.togglePlayPause()
                    }
                } else {
                    self.sleepTimerRemaining = remaining
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        sleepTimer = timer
    }

    func setStopAfterCurrentTrack() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepTimerEndDate = nil
        sleepTimerRemaining = nil
        stopAfterCurrentTrack = true
    }

    // MARK: - Queue Management

    func playNextInQueue(_ track: Track) {
        if currentTrack == nil {
            play(track: track)
        } else {
            upNext.insert(track, at: 0)
            prewarmUpcomingTracks()
        }
    }

    func appendToQueue(_ track: Track) {
        if currentTrack == nil {
            play(track: track)
        } else {
            upNext.append(track)
            if upNext.count <= 3 {
                prewarmUpcomingTracks()
            }
        }
    }

    func removeFromQueue(at offsets: IndexSet) {
        upNext.remove(atOffsets: offsets)
        prewarmUpcomingTracks()
    }

    func moveQueue(from source: IndexSet, to destination: Int) {
        upNext.move(fromOffsets: source, toOffset: destination)
        prewarmUpcomingTracks()
    }

    func clearQueue() {
        upNext.removeAll()
    }

    func clearHistory() {
        history.removeAll()
    }

    func ensureUpNextPopulatedIfNeeded() {
        guard upNext.isEmpty, autoPlayRelated, let current = currentTrack, current.isOnline else { return }
        prefetchRelatedTracks(for: current)
    }

    func jumpToQueuedTrack(_ track: Track) {
        guard let idx = upNext.firstIndex(where: { $0.id == track.id }) else { return }
        if let current = currentTrack {
            history.append(current)
        }
        let skipped = upNext.prefix(idx)
        history.append(contentsOf: skipped)
        upNext.removeFirst(idx + 1)
        startPlayback(of: track)

        if autoPlayRelated, track.isOnline, upNext.count < 3 {
            prefetchRelatedTracks(for: track)
        }
    }

    // MARK: - Internal Playback

    private func startPlayback(of track: Track, preserveOutgoing: Bool = false) {
        cleanupPlayers(preserveOutgoing: preserveOutgoing)
        isCrossfadeTriggeredForCurrentTrack = false
        isSeeking = false
        isScrubbing = false
        if !preserveOutgoing {
            incomingFadeMultiplier = 1.0
        }
        currentTrack = track
        currentTime = 0
        duration = track.duration

        // Prefetch synced lyrics immediately so opening Lyrics or Now Playing is instant
        Task {
            _ = await LyricsService.shared.fetchLyrics(
                title: track.title,
                artist: track.artist,
                duration: track.duration
            )
        }

        // Pre-warm next 2 queued tracks (stream URL + AVPlayerItem asset headers + lyrics)
        prewarmUpcomingTracks()
        analyzeTrackForMix(track)

        if track.isOnline, let localURL = track.localFileURL, FileManager.default.fileExists(atPath: localURL.path) {
            startLocalPlayback(of: track, fileURL: localURL)
        } else if let videoId = track.videoId {
            startOnlinePlayback(of: track, videoId: videoId)
        } else {
            startLocalPlayback(of: track, fileURL: track.url)
        }
    }

    private func startLocalPlayback(of track: Track, fileURL: URL, initialSeekTime: TimeInterval? = nil, autoPlay: Bool = true) {
        if abs(pitchSemitones) > 0.05 {
            do {
                let enginePlayer = try LocalTimePitchPlayer(
                    fileURL: fileURL,
                    rate: playbackRate,
                    pitchSemitones: pitchSemitones,
                    volume: targetPlayerVolume * incomingFadeMultiplier
                )
                enginePlayer.onFinished = { [weak self] in
                    self?.handleTrackFinished()
                }
                let resumeAt = initialSeekTime ?? consumePendingResumeTime(for: track)
                let seekTo = (resumeAt > 1.0 && resumeAt < enginePlayer.duration - 1.5) ? resumeAt : 0
                if autoPlay {
                    try enginePlayer.play(from: seekTo)
                }
                currentTime = seekTo
                localTimePitchPlayer = enginePlayer
                duration = enginePlayer.duration > 0 ? enginePlayer.duration : track.duration
                isPlaying = autoPlay
                isLoadingStream = false
                startTimer()
                updateNowPlayingInfo()
                onTrackPlayed?(track)
                return
            } catch {
                // Fall back to standard AVAudioPlayer if AVAudioFile fails
            }
        }

        do {
            let player = try AVAudioPlayer(contentsOf: fileURL)
            player.delegate = self
            player.enableRate = true
            player.rate = playbackRate
            player.volume = targetPlayerVolume * incomingFadeMultiplier
            player.prepareToPlay()
            let resumeAt = initialSeekTime ?? consumePendingResumeTime(for: track)
            if resumeAt > 1.0 && resumeAt < player.duration - 1.5 {
                player.currentTime = resumeAt
                currentTime = resumeAt
            }
            if autoPlay {
                player.play()
            }

            audioPlayer = player
            duration = player.duration > 0 ? player.duration : track.duration
            isPlaying = autoPlay
            isLoadingStream = false
            startTimer()
            updateNowPlayingInfo()
            onTrackPlayed?(track)
        } catch {
            isPlaying = false
            onPlaybackError?("Could not play \"\(track.title)\": \(error.localizedDescription)")
        }
    }

    private func storePreloadedStream(_ preloaded: PreloadedStream, for videoId: String) {
        preloadedItems[videoId] = preloaded
        preloadedInsertionOrder.removeAll { $0 == videoId }
        preloadedInsertionOrder.append(videoId)

        let maxCached = 4
        if preloadedItems.count > maxCached {
            let keepIDs = Set(upNext.prefix(3).compactMap(\.videoId))
            for candidate in preloadedInsertionOrder where preloadedItems.count > maxCached {
                if !keepIDs.contains(candidate) && candidate != currentTrack?.videoId {
                    preloadedItems.removeValue(forKey: candidate)
                }
            }
            preloadedInsertionOrder.removeAll { preloadedItems[$0] == nil }
        }
    }

    private func prewarmUpcomingTracks() {
        let upcoming = Array(upNext.prefix(3))
        guard !upcoming.isEmpty else { return }

        let keepIDs = Set(upcoming.compactMap(\.videoId) + (currentTrack?.videoId.map { [$0] } ?? []))
        for (vid, task) in inflightPreloadTasks where !keepIDs.contains(vid) {
            task.cancel()
            inflightPreloadTasks.removeValue(forKey: vid)
        }

        for (index, track) in upcoming.enumerated() {
            // Prefetch synced lyrics in background
            Task(priority: .utility) {
                _ = await LyricsService.shared.fetchLyrics(
                    title: track.title,
                    artist: track.artist,
                    duration: track.duration
                )
            }

            guard let videoId = track.videoId,
                  preloadedItems[videoId] == nil,
                  inflightPreloadTasks[videoId] == nil else {
                continue
            }

            if inflightPreloadTasks.count >= 3 {
                continue
            }

            let priority: TaskPriority = (index == 0) ? .userInitiated : .utility
            let task = Task<PreloadedStream?, Never>(priority: priority) { [weak self] in
                guard let self else { return nil }
                defer {
                    Task { @MainActor [weak self] in
                        self?.inflightPreloadTasks.removeValue(forKey: videoId)
                    }
                }

                guard let resolved = try? await LastWaveOnlineService.shared.resolveStream(
                    videoId: videoId,
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    duration: track.duration
                ), !Task.isCancelled else {
                    return nil
                }

                let asset = AVURLAsset(
                    url: resolved.url,
                    options: ["AVURLAssetHTTPHeaderFieldsKey": resolved.headers]
                )
                let item = AVPlayerItem(asset: asset)
                item.audioTimePitchAlgorithm = .spectral
                item.preferredForwardBufferDuration = 3.0
                Task.detached(priority: .utility) {
                    _ = try? await asset.load(.isPlayable)
                }

                let preloaded = PreloadedStream(item: item, duration: track.duration)
                self.storePreloadedStream(preloaded, for: videoId)
                return preloaded
            }
            inflightPreloadTasks[videoId] = task
        }
    }

    private var pendingPlaybackStartTime: CFAbsoluteTime?
    private var loggedFirstAudibleForCurrentTrack = false

    private func applyLazyAudioMixIfNeeded(to item: AVPlayerItem, trackId: Track.ID) {
        let needsDSP = EqualizerEngine.shared.isEnabled
            || AppPreferences.shared.skipSilenceEnabled
            || AppPreferences.shared.automixEnabled
            || currentTrackAnalysis == nil
        guard needsDSP, item.audioMix == nil else { return }
        let asset = item.asset
        Task { @MainActor [weak self, weak item] in
            guard let self, let item, self.currentTrack?.id == trackId else { return }
            if let mix = await EqualizerEngine.shared.makeAudioMix(for: asset) {
                if self.currentTrack?.id == trackId && item.audioMix == nil {
                    item.audioMix = mix
                }
            }
        }
    }

    private func startPreloadedStream(
        _ preloaded: PreloadedStream,
        track: Track,
        videoId: String,
        playStart: CFAbsoluteTime,
        joinedInflight: Bool
    ) {
        let player = AVPlayer(playerItem: preloaded.item)
        player.volume = self.targetPlayerVolume * self.incomingFadeMultiplier
        player.automaticallyWaitsToMinimizeStalling = false

        self.avPlayer = player
        Task { [weak self] in
            await self?.applyLoudnessNormalization(forVideoId: videoId)
        }
        self.attachAVPlayerObservers(to: player, item: preloaded.item)
        let resumeAt = self.consumePendingResumeTime(for: track)
        if resumeAt > 1.0 {
            let cm = CMTime(seconds: resumeAt, preferredTimescale: 600)
            player.seek(to: cm)
            self.currentTime = resumeAt
        }
        player.playImmediately(atRate: self.playbackRate)

        self.isLoadingStream = false
        self.consecutiveStreamFailures = 0
        PlaybackDiagnosticsStore.shared.clearBanner()
        self.isPlaying = true
        if preloaded.duration > 0 {
            self.duration = preloaded.duration
        }
        self.updateNowPlayingInfo()
        self.onTrackPlayed?(track)
        self.applyLazyAudioMixIfNeeded(to: preloaded.item, trackId: track.id)

        let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - playStart) * 1000)
        let label = joinedInflight ? "joinedInflightPreload" : "preloadedItem"
        print("[SurMusic Timing] \(label) start: \(elapsedMs)ms track=\"\(track.title)\"")
    }

    private func startOnlinePlayback(of track: Track, videoId: String) {
        let playStart = CFAbsoluteTimeGetCurrent()
        pendingPlaybackStartTime = playStart
        loggedFirstAudibleForCurrentTrack = false

        // Instant path: if AVPlayerItem was already pre-warmed, start immediately with zero resolve delay!
        if let preloaded = preloadedItems.removeValue(forKey: videoId) {
            startPreloadedStream(preloaded, track: track, videoId: videoId, playStart: playStart, joinedInflight: false)
            return
        }

        isLoadingStream = true
        isPlaying = false

        // Join in-flight preload task if this track is already resolving in the background
        if let inflightTask = inflightPreloadTasks[videoId] {
            streamResolveTask = Task { [weak self] in
                if let preloaded = await inflightTask.value {
                    guard !Task.isCancelled, let self, self.currentTrack?.id == track.id else { return }
                    self.preloadedItems.removeValue(forKey: videoId)
                    self.startPreloadedStream(preloaded, track: track, videoId: videoId, playStart: playStart, joinedInflight: true)
                    return
                }
                guard !Task.isCancelled, let self, self.currentTrack?.id == track.id else { return }
                await self.resolveAndStartOnlineStream(track: track, videoId: videoId, playStart: playStart)
            }
            return
        }

        streamResolveTask = Task { [weak self] in
            guard let self else { return }
            await self.resolveAndStartOnlineStream(track: track, videoId: videoId, playStart: playStart)
        }
    }

    private func resolveAndStartOnlineStream(
        track: Track,
        videoId: String,
        playStart: CFAbsoluteTime
    ) async {
        do {
            let resolveStart = CFAbsoluteTimeGetCurrent()
            let resolved = try await LastWaveOnlineService.shared.resolveStream(
                videoId: videoId,
                title: track.title,
                artist: track.artist,
                album: track.album,
                duration: track.duration
            )
            let resolveMs = Int((CFAbsoluteTimeGetCurrent() - resolveStart) * 1000)
            guard !Task.isCancelled, self.currentTrack?.id == track.id else { return }

            let asset = AVURLAsset(
                url: resolved.url,
                options: ["AVURLAssetHTTPHeaderFieldsKey": resolved.headers]
            )
            let item = AVPlayerItem(asset: asset)
            item.audioTimePitchAlgorithm = .spectral
            item.preferredForwardBufferDuration = 2.5
            print("[SurMusic Timing] coldResolve start: resolveStream=\(resolveMs)ms track=\"\(track.title)\"")
            let player = AVPlayer(playerItem: item)
            await self.applyLoudnessNormalization(forVideoId: videoId)
            player.volume = self.targetPlayerVolume * self.incomingFadeMultiplier
            player.automaticallyWaitsToMinimizeStalling = false

            self.avPlayer = player
            self.attachAVPlayerObservers(to: player, item: item)
            let resumeAt = self.consumePendingResumeTime(for: track)
            if resumeAt > 1.0 {
                let cm = CMTime(seconds: resumeAt, preferredTimescale: 600)
                await player.seek(to: cm)
                self.currentTime = resumeAt
            }
            player.playImmediately(atRate: self.playbackRate)

            self.isLoadingStream = false
            self.consecutiveStreamFailures = 0
            PlaybackDiagnosticsStore.shared.clearBanner()
            self.isPlaying = true
            self.updateNowPlayingInfo()
            self.onTrackPlayed?(track)
            self.applyLazyAudioMixIfNeeded(to: item, trackId: track.id)

            if let loadedDuration = try? await asset.load(.duration) {
                var secs = CMTimeGetSeconds(loadedDuration)
                if let audioTrack = try? await asset.loadTracks(withMediaType: .audio).first,
                   let timeRange = try? await audioTrack.load(.timeRange) {
                    let trackSecs = CMTimeGetSeconds(timeRange.duration)
                    if trackSecs.isFinite && trackSecs > 10 && abs(trackSecs - track.duration) < abs(secs - track.duration) {
                        secs = trackSecs
                    }
                }
                let isSuspiciouslyLong = track.duration > 30 && secs > track.duration * 1.35
                if secs.isFinite && secs > 0, !isSuspiciouslyLong, self.currentTrack?.id == track.id {
                    self.duration = secs
                    self.updateNowPlayingInfo()
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            self.isLoadingStream = false
            self.isPlaying = false
            let kind: PlaybackFailureKind = {
                if let oe = error as? LastWaveOnlineService.OnlineError {
                    return oe.failureKind
                }
                return PlaybackFailureKind.classify(error: error)
            }()
            PlaybackDiagnosticsStore.shared.showFailure(
                trackTitle: track.title,
                videoId: videoId,
                kind: kind,
                detail: error.localizedDescription
            )
            self.onPlaybackError?("Could not stream \"\(track.title)\": \(error.localizedDescription)")

            self.consecutiveStreamFailures += 1
            let hasNextInQueue = !self.upNext.isEmpty
            if hasNextInQueue && self.consecutiveStreamFailures < 3 {
                let failedTrackId = track.id
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 1_800_000_000)
                    guard let self,
                          self.currentTrack?.id == failedTrackId,
                          !self.isPlaying,
                          !self.isLoadingStream else { return }
                    self.playNext()
                }
            }
        }
    }

    private var consecutiveStreamFailures: Int = 0

    func retryCurrentTrack() {
        guard let track = currentTrack else { return }
        consecutiveStreamFailures = 0
        PlaybackDiagnosticsStore.shared.clearBanner()
        startPlayback(of: track)
    }

    private func attachAVPlayerObservers(to player: AVPlayer, item: AVPlayerItem) {
        let interval = CMTime(seconds: 0.1, preferredTimescale: 600)
        avTimeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self, weak player] time in
            Task { @MainActor [weak self, weak player] in
                guard let self,
                      let player,
                      self.avPlayer === player,
                      !self.isScrubbing,
                      !self.isSeeking else { return }
                let secs = CMTimeGetSeconds(time)
                if secs.isFinite && secs >= 0 {
                    self.lastPlaybackClockDate = Date()
                    self.currentTime = secs
                    self.persistPositionIfNeeded(secs)
                    self.checkSkipSilence(currentTime: secs)
                    self.checkCrossfadeTrigger(currentTime: secs)
                }
            }
        }

        avEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleTrackFinished()
            }
        }

        avStatusObserver = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] observedPlayer, _ in
            let status = observedPlayer.timeControlStatus
            Task { @MainActor [weak self] in
                guard let self, self.avPlayer === observedPlayer else { return }
                switch status {
                case .waitingToPlayAtSpecifiedRate:
                    self.isLoadingStream = true
                case .playing, .paused:
                    self.isLoadingStream = false
                @unknown default:
                    self.isLoadingStream = false
                }
            }
        }
    }

    private func handleTrackFinished() {
        if stopAfterCurrentTrack {
            stopAfterCurrentTrack = false
            stopPlayback()
        } else {
            playNext()
        }
    }

    private func cleanupPlayers(preserveOutgoing: Bool = false) {
        streamResolveTask?.cancel()
        streamResolveTask = nil

        isSeeking = false
        isScrubbing = false
        if !preserveOutgoing {
            cleanupOutgoingPlayers()
        }

        stopTimer()
        audioPlayer?.stop()
        audioPlayer = nil
        localTimePitchPlayer?.stop()
        localTimePitchPlayer = nil

        if let obs = avTimeObserver, let oldPlayer = avPlayer {
            oldPlayer.removeTimeObserver(obs)
        }
        avTimeObserver = nil
        avStatusObserver?.invalidate()
        avStatusObserver = nil

        if let endObs = avEndObserver {
            NotificationCenter.default.removeObserver(endObs)
        }
        avEndObserver = nil

        let oldPlayer = avPlayer
        avPlayer = nil
        oldPlayer?.pause()
        oldPlayer?.replaceCurrentItem(with: nil)
        isLoadingStream = false
    }

    private func cleanupOutgoingPlayers() {
        crossfadeTask?.cancel()
        crossfadeTask = nil

        outgoingAudioPlayer?.stop()
        outgoingAudioPlayer = nil

        if let oldOut = outgoingAVPlayer {
            outgoingAVPlayer = nil
            oldOut.pause()
            oldOut.replaceCurrentItem(with: nil)
        }
        incomingFadeMultiplier = 1.0
    }

    private var consecutiveSilenceTicks: Int = 0
    private var lastSkipSilenceJumpDate: Date = .distantPast

    private func checkSkipSilence(currentTime secs: TimeInterval) {
        guard AppPreferences.shared.skipSilenceEnabled,
              isPlaying,
              avPlayer != nil,
              duration > 15
        else {
            consecutiveSilenceTicks = 0
            return
        }

        let peak = EqualizerEngine.shared.sharedDSP.lastPeakAmplitude
        let isSilent = peak < 0.004

        guard isSilent else {
            consecutiveSilenceTicks = 0
            return
        }

        consecutiveSilenceTicks += 1

        if secs < 8.0,
           consecutiveSilenceTicks >= 2,
           Date().timeIntervalSince(lastSkipSilenceJumpDate) > 0.6 {
            lastSkipSilenceJumpDate = Date()
            consecutiveSilenceTicks = 0
            seek(to: min(secs + 0.75, duration - 1.0))
            return
        }

        if secs > 20.0,
           secs >= duration - 14.0,
           consecutiveSilenceTicks >= 5,
           !isCrossfadeTriggeredForCurrentTrack {
            consecutiveSilenceTicks = 0
            if !upNext.isEmpty {
                isCrossfadeTriggeredForCurrentTrack = true
                handleTrackFinished()
            }
        }
    }

    private func analyzeTrackForMix(_ track: Track) {
        mixAnalysisTask?.cancel()
        LiveAudioAnalysisBuffer.shared.reset()
        plannedNextMix = nil
        let trackID = track.id

        mixAnalysisTask = Task { [weak self] in
            guard let self else { return }
            if let cached = await AutomixAnalyzer.shared.cachedAnalysis(for: track) {
                guard !Task.isCancelled, self.currentTrack?.id == trackID else { return }
                self.currentTrackAnalysis = cached
            } else {
                self.currentTrackAnalysis = nil
                let localURL: URL? = if track.isOnline {
                    (track.localFileURL != nil && FileManager.default.fileExists(atPath: track.localFileURL!.path)) ? track.localFileURL : nil
                } else {
                    track.url
                }

                if let fileURL = localURL {
                    let analyzed = await AutomixAnalyzer.shared.analyzeLocalFile(url: fileURL, for: track)
                    guard !Task.isCancelled, self.currentTrack?.id == trackID else { return }
                    self.currentTrackAnalysis = analyzed
                } else {
                    // Online stream: let the MTAudioProcessingTap buffer ~5s of audio, then analyze BPM & Key
                    for waitSec in [5.5, 4.5, 6.0] {
                        try? await Task.sleep(nanoseconds: UInt64(waitSec * 1_000_000_000))
                        guard !Task.isCancelled, self.currentTrack?.id == trackID else { return }
                        if let analyzed = await AutomixAnalyzer.shared.analyzeLiveBuffer(for: track) {
                            self.currentTrackAnalysis = analyzed
                            break
                        }
                    }
                }
            }

            // Pre-analyze the next track if local/downloaded and pre-plan the upcoming transition
            guard !Task.isCancelled, self.currentTrack?.id == trackID, let next = self.upNext.first else { return }
            if !next.isOnline {
                _ = await AutomixAnalyzer.shared.analyzeLocalFile(url: next.url, for: next)
            } else if let localNext = next.localFileURL, FileManager.default.fileExists(atPath: localNext.path) {
                _ = await AutomixAnalyzer.shared.analyzeLocalFile(url: localNext, for: next)
            }
            guard !Task.isCancelled, self.currentTrack?.id == trackID else { return }
            let plan = await AutomixAnalyzer.shared.planMix(
                from: track,
                oldDuration: max(self.duration, track.duration),
                to: next,
                newDuration: next.duration,
                automix: AppPreferences.shared.automixEnabled,
                configuredFade: AppPreferences.shared.crossfadeSeconds
            )
            let pairKey = "\(AutomixAnalyzer.trackKey(for: track))->\(AutomixAnalyzer.trackKey(for: next))"
            self.plannedNextMix = (pairKey, plan)
        }
    }

    private func checkCrossfadeTrigger(currentTime secs: TimeInterval) {
        let automix = AppPreferences.shared.automixEnabled
        let configuredFade = AppPreferences.shared.crossfadeSeconds
        guard (automix || configuredFade > 0),
              !isCrossfadeTriggeredForCurrentTrack,
              isPlaying,
              repeatMode != .one,
              !stopAfterCurrentTrack,
              let current = currentTrack,
              let next = upNext.first
        else { return }

        let pairKey = "\(AutomixAnalyzer.trackKey(for: current))->\(AutomixAnalyzer.trackKey(for: next))"
        let preplanned = (plannedNextMix?.pairKey == pairKey) ? plannedNextMix?.plan : nil
        let fadeDuration = preplanned?.length ?? (automix ? max(configuredFade, 6.0) : configuredFade)

        guard fadeDuration > 0,
              duration > fadeDuration + 5.0,
              secs >= duration - fadeDuration
        else { return }

        isCrossfadeTriggeredForCurrentTrack = true
        let remaining = max(2.0, duration - secs)
        let effectiveDuration = min(fadeDuration, remaining)
        beginCrossfadeToNextTrack(
            fadeDuration: effectiveDuration,
            smartAutomix: automix,
            preplanned: preplanned
        )
    }

    private func beginCrossfadeToNextTrack(fadeDuration: TimeInterval, smartAutomix: Bool = false, preplanned: MixPlan? = nil) {
        cleanupOutgoingPlayers()

        // Detach observers from current player and move it to outgoing slot
        if let obs = avTimeObserver, let activeAV = avPlayer {
            activeAV.removeTimeObserver(obs)
        }
        avTimeObserver = nil
        avStatusObserver?.invalidate()
        avStatusObserver = nil
        if let endObs = avEndObserver {
            NotificationCenter.default.removeObserver(endObs)
        }
        avEndObserver = nil

        if let activeAV = avPlayer {
            outgoingAVPlayer = activeAV
            avPlayer = nil
        }
        if let activeLocal = audioPlayer {
            activeLocal.delegate = nil
            outgoingAudioPlayer = activeLocal
            audioPlayer = nil
        }

        let outStartVolume = targetPlayerVolume
        incomingFadeMultiplier = 0.0

        let outgoingTrack = currentTrack
        let outgoingDur = duration
        let next = upNext.removeFirst()
        if let current = outgoingTrack {
            history.append(current)
        }

        let plan = preplanned ?? MixPlan(
            length: fadeDuration,
            tempoRatio: 1.0,
            oldBPM: currentTrackAnalysis?.bpm,
            newBPM: nil,
            oldKey: currentTrackAnalysis?.key,
            newKey: nil,
            outcome: smartAutomix ? .unheard : .crossfade,
            isAutomatic: smartAutomix
        )
        if let outgoingTrack {
            activeMix = ActiveMixStatus(
                plan: plan,
                outgoing: outgoingTrack,
                incoming: next,
                startedAt: Date(),
                isRunning: true
            )
        }

        startPlayback(of: next, preserveOutgoing: true)
        if autoPlayRelated, next.isOnline, upNext.count < 3 {
            prefetchRelatedTracks(for: next)
        }

        let effectiveFade = max(2.0, min(plan.length, outgoingDur / 3.0))
        let totalRuntime = plan.isBeatMatched ? (effectiveFade + MixPlan.tempoGlideSeconds) : effectiveFade

        crossfadeTask = Task { @MainActor [weak self] in
            let stepNs: UInt64 = 33_000_000 // ~30 fps smooth ramp
            var fadeStart: Date?
            var cleanedOutgoing = false

            while !Task.isCancelled {
                guard let self else { return }
                if fadeStart == nil {
                    if self.isLoadingStream && self.avPlayer == nil && self.audioPlayer == nil {
                        try? await Task.sleep(nanoseconds: stepNs)
                        continue
                    }
                    fadeStart = Date()
                    if let outgoingTrack {
                        self.activeMix = ActiveMixStatus(
                            plan: plan,
                            outgoing: outgoingTrack,
                            incoming: next,
                            startedAt: fadeStart!,
                            isRunning: true
                        )
                    }
                    if plan.isBeatMatched {
                        self.avPlayer?.currentItem?.audioTimePitchAlgorithm = .timeDomain
                    }
                }

                let elapsed = Date().timeIntervalSince(fadeStart ?? Date())
                if elapsed <= effectiveFade {
                    let rawProgress = min(1.0, max(0.0, elapsed / effectiveFade))
                    let gains = plan.volumes(at: rawProgress)

                    self.outgoingAVPlayer?.volume = outStartVolume * gains.outgoing
                    self.outgoingAudioPlayer?.volume = outStartVolume * gains.outgoing
                    self.incomingFadeMultiplier = gains.incoming
                    let activeVol = self.targetPlayerVolume * gains.incoming
                    self.avPlayer?.volume = activeVol
                    self.audioPlayer?.volume = activeVol
                } else if !cleanedOutgoing {
                    cleanedOutgoing = true
                    self.incomingFadeMultiplier = 1.0
                    let fullVol = self.targetPlayerVolume
                    self.avPlayer?.volume = fullVol
                    self.audioPlayer?.volume = fullVol
                    self.outgoingAudioPlayer?.stop()
                    self.outgoingAudioPlayer = nil
                    if let oldOut = self.outgoingAVPlayer {
                        self.outgoingAVPlayer = nil
                        oldOut.pause()
                        oldOut.replaceCurrentItem(with: nil)
                    }
                }

                if plan.isBeatMatched && self.isPlaying {
                    let targetRate = Float(plan.incomingRate(at: elapsed, baseRate: Double(self.playbackRate)))
                    if let player = self.avPlayer, abs(player.rate - targetRate) > 0.002 {
                        player.rate = targetRate
                    }
                }

                if elapsed >= totalRuntime {
                    break
                }
                try? await Task.sleep(nanoseconds: stepNs)
            }
            guard !Task.isCancelled, let self else { return }
            self.incomingFadeMultiplier = 1.0
            let fullVol = self.targetPlayerVolume
            self.avPlayer?.volume = fullVol
            self.audioPlayer?.volume = fullVol
            if plan.isBeatMatched && self.isPlaying, let player = self.avPlayer {
                player.rate = self.playbackRate
            }
            if var currentMix = self.activeMix {
                currentMix.isRunning = false
                self.activeMix = currentMix
            }
            self.cleanupOutgoingPlayers()
        }
    }

    private func stopPlayback() {
        cleanupPlayers()
        isPlaying = false
        currentTime = 0
        updateNowPlayingInfo()
    }

    private func consumePendingResumeTime(for track: Track) -> TimeInterval {
        let key = AppPreferences.shared.playbackKey(for: track)
        guard pendingResumeTrackKey == key, pendingResumeTime > 1.0 else {
            pendingResumeTime = 0
            pendingResumeTrackKey = ""
            return 0
        }
        let t = pendingResumeTime
        pendingResumeTime = 0
        pendingResumeTrackKey = ""
        return t
    }

    private func persistPositionIfNeeded(_ secs: TimeInterval) {
        let tick = Int(secs)
        guard tick != lastSavedPositionTick, tick % 2 == 0 else { return }
        lastSavedPositionTick = tick
        AppPreferences.shared.savePlaybackPosition(track: currentTrack, time: secs)
    }

    private func startTimer() {
        stopTimer()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isScrubbing else { return }
                if let lp = self.localTimePitchPlayer {
                    let secs = lp.currentTime
                    self.lastPlaybackClockDate = Date()
                    self.currentTime = secs
                    self.persistPositionIfNeeded(secs)
                    self.checkCrossfadeTrigger(currentTime: secs)
                    return
                }
                guard let player = self.audioPlayer else { return }
                let secs = player.currentTime
                self.lastPlaybackClockDate = Date()
                self.currentTime = secs
                self.persistPositionIfNeeded(secs)
                self.checkCrossfadeTrigger(currentTime: secs)
            }
        }
    }

    private func stopTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    // MARK: - AVAudioPlayerDelegate

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if flag {
                self.handleTrackFinished()
            } else {
                self.isPlaying = false
                self.stopTimer()
            }
        }
    }

    // MARK: - macOS Media Keys & Now Playing Info

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isPlaying else { return }
                self.togglePlayPause()
            }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying else { return }
                self.togglePlayPause()
            }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.togglePlayPause()
            }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.playNext()
            }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.playPrevious()
            }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor [weak self] in
                self?.seek(to: posEvent.positionTime)
            }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        let center = MPNowPlayingInfoCenter.default()
        guard let track = currentTrack else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]

        if let data = track.artworkData, let uiImage = UIImage(data: data) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: uiImage.size) { _ in uiImage }
        } else if let url = track.artworkURL {
            if let cachedImage = nowPlayingArtworkCache[url] {
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: cachedImage.size) { _ in cachedImage }
            } else {
                if let fallback = UIImage(named: "SurMusicBrand") {
                    info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: fallback.size) { _ in fallback }
                }
                fetchNowPlayingArtworkIfNeeded(for: url)
            }
        } else if let fallback = UIImage(named: "SurMusicBrand") {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: fallback.size) { _ in fallback }
        }

        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused
    }

    private func fetchNowPlayingArtworkIfNeeded(for url: URL) {
        guard nowPlayingArtworkCache[url] == nil, artworkFetchURL != url else { return }
        artworkFetchTask?.cancel()
        artworkFetchURL = url
        artworkFetchTask = Task { [weak self] in
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard !Task.isCancelled, let image = UIImage(data: data) else { return }
                await MainActor.run {
                    guard let self else { return }
                    self.nowPlayingArtworkCache[url] = image
                    if self.artworkFetchURL == url {
                        self.artworkFetchURL = nil
                    }
                    if self.currentTrack?.artworkURL == url {
                        self.updateNowPlayingInfo()
                    }
                }
            } catch {
                await MainActor.run {
                    if self?.artworkFetchURL == url {
                        self?.artworkFetchURL = nil
                    }
                }
            }
        }
    }
}
