import SwiftUI
import AVFoundation
import UIKit

/// Muted AVPlayerLayer video view synchronized to AudioPlayerEngine,
/// sized for iPhone with Fit/Fill toggle and LastWave-style custom YouTube URL override.
struct SyncedVideoView: View {
    let track: Track
    @Bindable var player: AudioPlayerEngine

    @State private var videoPlayer: AVPlayer?
    @State private var isLoadingVideo = true
    @State private var videoError: String?
    @State private var isSeekingVideo = false
    @State private var lastSyncWallTime: Date = .distantPast
    @State private var lastTrackKey: String = ""
    @State private var videoAspectRatio: CGFloat = 16.0 / 9.0
    @State private var fillScreen = false
    @State private var showCustomURLSheet = false
    @State private var customURLInput = ""
    @State private var reloadToken = UUID()

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.black.opacity(0.85))

                if let videoPlayer {
                    IOSVideoLayerRepresentable(player: videoPlayer, fillScreen: fillScreen)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                if isLoadingVideo {
                    SurMusicLoaderView(title: "Loading Video...", compact: true)
                } else if let videoError {
                    VStack(spacing: 10) {
                        Image(systemName: "video.slash")
                            .font(.title3)
                            .foregroundStyle(.white.opacity(0.7))
                        Text(videoError)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                            .multilineTextAlignment(.center)
                        Button("Paste YouTube URL") {
                            customURLInput = ""
                            showCustomURLSheet = true
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .liquidGlassCapsule()
                    }
                    .padding()
                }
            }
            .aspectRatio(fillScreen ? nil : videoAspectRatio, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: 20, y: 10)

            // Corner glass controls: Custom YouTube URL + Fit/Fill toggle
            HStack(spacing: 8) {
                Button {
                    Haptics.light()
                    customURLInput = AppPreferences.shared.customVideoID(for: track) ?? ""
                    showCustomURLSheet = true
                } label: {
                    Image(systemName: "link")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(AppPreferences.shared.customVideoID(for: track) != nil ? Color.surAccent : .white)
                        .frame(width: 30, height: 30)
                        .liquidGlassCircle()
                }

                if videoPlayer != nil && !isLoadingVideo {
                    Button {
                        Haptics.selection()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            fillScreen.toggle()
                        }
                    } label: {
                        Image(systemName: fillScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .liquidGlassCircle()
                    }
                }
            }
            .padding(10)
        }
        .task(id: "\(track.videoId ?? track.id.uuidString)|\(reloadToken.uuidString)") {
            await loadVideo()
        }
        .onChange(of: player.isPlaying) { _, playing in
            guard let vp = videoPlayer else { return }
            if playing {
                vp.rate = player.playbackRate
            } else {
                vp.pause()
            }
        }
        .onChange(of: player.currentTime) { _, audioTime in
            syncIfNeeded(audioTime: audioTime)
        }
        .onDisappear {
            videoPlayer?.pause()
            videoPlayer?.replaceCurrentItem(with: nil)
            videoPlayer = nil
        }
        .sheet(isPresented: $showCustomURLSheet) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Use a Custom YouTube Video")
                        .font(.headline)
                    Text("If the automatic video doesn't match, paste any YouTube or YouTube Music link (or 11-character video ID) for \"\(track.title)\".")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField("https://youtu.be/... or video ID", text: $customURLInput)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .padding(14)
                        .liquidGlass(cornerRadius: 14)

                    HStack(spacing: 10) {
                        Button("Apply Video") {
                            if let extracted = Self.extractYouTubeVideoID(from: customURLInput) {
                                AppPreferences.shared.setCustomVideoID(extracted, for: track)
                                lastTrackKey = ""
                                reloadToken = UUID()
                                showCustomURLSheet = false
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.surAccent, in: Capsule())
                        .foregroundStyle(.white)
                        .disabled(Self.extractYouTubeVideoID(from: customURLInput) == nil)

                        if AppPreferences.shared.customVideoID(for: track) != nil {
                            Button("Reset Auto") {
                                AppPreferences.shared.setCustomVideoID(nil, for: track)
                                lastTrackKey = ""
                                reloadToken = UUID()
                                showCustomURLSheet = false
                            }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .liquidGlassCapsule()
                        }
                    }

                    Spacer()
                }
                .padding()
                .navigationTitle("Video Source")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Close") { showCustomURLSheet = false }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    static func extractYouTubeVideoID(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let idPattern = #"^[A-Za-z0-9_-]{11}$"#
        if trimmed.range(of: idPattern, options: .regularExpression) != nil {
            return trimmed
        }
        if let url = URL(string: trimmed),
           let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            if let v = comps.queryItems?.first(where: { $0.name == "v" })?.value,
               v.range(of: idPattern, options: .regularExpression) != nil {
                return v
            }
            let parts = url.pathComponents.filter { $0 != "/" }
            if let host = url.host?.lowercased(), host.contains("youtu.be"), let first = parts.first,
               first.range(of: idPattern, options: .regularExpression) != nil {
                return first
            }
            for marker in ["shorts", "live", "embed", "v"] {
                if let idx = parts.firstIndex(of: marker), idx + 1 < parts.count {
                    let candidate = parts[idx + 1]
                    if candidate.range(of: idPattern, options: .regularExpression) != nil {
                        return candidate
                    }
                }
            }
        }
        return nil
    }

    private func loadVideo() async {
        let overrideID = AppPreferences.shared.customVideoID(for: track)
        let key = "\(track.videoId ?? track.id.uuidString)|\(overrideID ?? "auto")"
        guard key != lastTrackKey || videoPlayer == nil else { return }
        lastTrackKey = key
        isLoadingVideo = true
        videoError = nil
        videoAspectRatio = 16.0 / 9.0
        videoPlayer?.pause()
        videoPlayer = nil

        let baseVideoID = overrideID ?? track.videoId
        guard let videoID = baseVideoID, !videoID.isEmpty else {
            isLoadingVideo = false
            videoError = "Video unavailable for local tracks."
            return
        }

        do {
            let bundle = try await LastWaveOnlineService.shared.resolveVideoStreams(
                videoId: videoID,
                title: track.title,
                artist: track.artist,
                overrideVideoId: overrideID
            )
            let resolved = bundle.defaultStream
            guard !Task.isCancelled else { return }

            let asset = AVURLAsset(url: resolved.url)
            if let videoTrack = try? await asset.loadTracks(withMediaType: .video).first,
               let naturalSize = try? await videoTrack.load(.naturalSize),
               let transform = try? await videoTrack.load(.preferredTransform) {
                let transformed = naturalSize.applying(transform)
                let w = abs(transformed.width)
                let h = abs(transformed.height)
                if w > 0 && h > 0 {
                    videoAspectRatio = max(0.56, min(2.4, w / h))
                }
            }

            let item = AVPlayerItem(asset: asset)
            item.preferredForwardBufferDuration = 12
            let vp = AVPlayer(playerItem: item)
            vp.isMuted = true
            vp.automaticallyWaitsToMinimizeStalling = true

            let startSec = player.livePlaybackTime + bundle.introOffsetSeconds
            if startSec > 0.5 {
                let cm = CMTime(seconds: startSec, preferredTimescale: 600)
                await vp.seek(
                    to: cm,
                    toleranceBefore: CMTime(seconds: 0.4, preferredTimescale: 600),
                    toleranceAfter: CMTime(seconds: 0.4, preferredTimescale: 600)
                )
            }
            if player.isPlaying {
                vp.rate = player.playbackRate
            }
            videoPlayer = vp
            isLoadingVideo = false
        } catch {
            if !Task.isCancelled {
                isLoadingVideo = false
                videoError = "Could not load synced video."
            }
        }
    }

    private func syncIfNeeded(audioTime: TimeInterval) {
        guard let vp = videoPlayer,
              !isSeekingVideo,
              vp.currentItem?.status == .readyToPlay,
              Date().timeIntervalSince(lastSyncWallTime) >= 1.2 else { return }

        let videoSec = vp.currentTime().seconds
        guard videoSec.isFinite else { return }
        let drift = abs(videoSec - audioTime)
        guard drift > 1.0 else { return }

        isSeekingVideo = true
        lastSyncWallTime = Date()
        let target = CMTime(seconds: audioTime, preferredTimescale: 600)
        let tol = CMTime(seconds: 0.4, preferredTimescale: 600)
        vp.seek(to: target, toleranceBefore: tol, toleranceAfter: tol) { _ in
            Task { @MainActor in
                isSeekingVideo = false
                if player.isPlaying {
                    vp.rate = player.playbackRate
                }
            }
        }
    }
}

private struct IOSVideoLayerRepresentable: UIViewRepresentable {
    let player: AVPlayer
    let fillScreen: Bool

    func makeUIView(context: Context) -> VideoLayerContainerView {
        let view = VideoLayerContainerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = fillScreen ? .resizeAspectFill : .resizeAspect
        return view
    }

    func updateUIView(_ uiView: VideoLayerContainerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
        uiView.playerLayer.videoGravity = fillScreen ? .resizeAspectFill : .resizeAspect
    }
}

private final class VideoLayerContainerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
