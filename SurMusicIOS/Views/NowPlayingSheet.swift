import SwiftUI

enum NowPlayingMode: String, CaseIterable {
    case artwork = "Artwork"
    case video = "Video"
    case lyrics = "Lyrics"
    case queue = "Up Next"
}

struct NowPlayingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var artworkNamespace
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine

    @State private var mode: NowPlayingMode = .artwork
    @State private var lyricsImmersive = false
    @State private var immersiveTimerTask: Task<Void, Never>?
    @State private var isModeTransitioning = false
    @State private var modeTransitionTask: Task<Void, Never>?
    @State private var showEqualizer = false
    @State private var canvasURL: URL?
    @State private var palette: ArtworkPalette = .fallback
    @State private var dragOffsetY: CGFloat = 0
    @State private var isDownloadingTrack = false
    @State private var showDownloadedTick = false
    @State private var showNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var toastMessage: String?
    @State private var syncedLines: [LyricLine] = []

    private var isFullTabMode: Bool {
        mode == .lyrics || mode == .queue
    }

    private var modeTransitionAnimation: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.22)
            : .spring(response: 0.5, dampingFraction: 0.86)
    }

    var body: some View {
        ZStack {
            if let track = player.currentTrack {
                FluidArtworkBackdrop(
                    track: track,
                    palette: palette,
                    isPlaying: player.isPlaying && mode != .queue,
                    isLyricsActive: mode == .lyrics,
                    isTransitioning: isModeTransitioning,
                    canvasURL: (!isModeTransitioning && (mode == .artwork || mode == .lyrics)) ? canvasURL : nil
                )
                .ignoresSafeArea()

                VStack(spacing: 12) {
                    // Top Bar: Standard Now Playing grabber vs LastWave Mini Track Header (in Lyrics / Up Next)
                    if !(mode == .lyrics && lyricsImmersive) {
                        topHeader(track: track)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    // Main Content Area: ZStack keeps stages mounted with opacity/offset transitions (no if/else insertion)
                    ZStack {
                        // Artwork or Video stage strictly bounded to available iPhone space
                        VStack(spacing: 10) {
                            GeometryReader { stageGeo in
                                let side = min(stageGeo.size.width - 12, stageGeo.size.height - 8, 320)
                                Group {
                                    if mode == .video {
                                        SyncedVideoView(track: track, player: player)
                                            .frame(maxWidth: stageGeo.size.width, maxHeight: min(stageGeo.size.height, stageGeo.size.width * 0.78))
                                    } else {
                                        artworkStage(track: track, size: max(180, side))
                                    }
                                }
                                .frame(width: stageGeo.size.width, height: stageGeo.size.height, alignment: .center)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()

                            // Live small lyric line below Artwork / Video (tap to open full Lyrics)
                            MiniLyricLinePill(
                                track: track,
                                player: player,
                                syncedLines: syncedLines,
                                onTap: {
                                    Haptics.selection()
                                    switchMode(to: .lyrics)
                                }
                            )
                        }
                        .opacity((mode == .artwork || mode == .video) ? 1 : 0)
                        .allowsHitTesting(mode == .artwork || mode == .video)

                        // Lyrics stage: fades in from below
                        LyricsKaraokeView(
                            track: track,
                            player: player,
                            isImmersive: $lyricsImmersive,
                            isTransitioning: isModeTransitioning,
                            onUserInteraction: {
                                restartImmersiveTimer()
                            }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .opacity(mode == .lyrics ? 1 : 0)
                        .offset(y: (mode == .lyrics || reduceMotion) ? 0 : 28)
                        .allowsHitTesting(mode == .lyrics)

                        // Up Next Queue stage
                        queueStage(current: track)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .opacity(mode == .queue ? 1 : 0)
                            .allowsHitTesting(mode == .queue)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // Track Metadata + Full Transport Controls (shown in Artwork/Video) OR Same Transport (in Lyrics/Queue)
                    if isFullTabMode {
                        if !(mode == .lyrics && lyricsImmersive) {
                            transportControls
                                .transition(.opacity)
                        }
                    } else {
                        fullNowPlayingControls(track: track)
                            .transition(.opacity)
                    }

                    // Bottom Apple Music Icon Row (always visible unless immersive fullscreen lyrics is active)
                    if !(mode == .lyrics && lyricsImmersive) {
                        bottomIconRow
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, 20)
                .statusBarHidden(mode == .lyrics && lyricsImmersive)
                .persistentSystemOverlays(mode == .lyrics && lyricsImmersive ? .hidden : .automatic)
                .onChange(of: track.id) { _, _ in
                    if mode == .lyrics {
                        withAnimation(modeTransitionAnimation) {
                            lyricsImmersive = false
                        }
                        restartImmersiveTimer()
                    }
                }
                .onDisappear {
                    cancelImmersiveTimer()
                    modeTransitionTask?.cancel()
                }
                .task(id: track.videoId ?? track.id.uuidString) {
                    palette = await ArtworkPaletteExtractor.shared.palette(for: track)
                    async let canvasTask = CanvasService.shared.fetchSongCanvas(title: track.title, artist: track.artist, album: track.album)
                    async let lyricsTask = LyricsService.shared.fetchLyrics(title: track.title, artist: track.artist, duration: track.duration)

                    if AppPreferences.shared.animatedCanvasEnabled, let asset = await canvasTask {
                        canvasURL = asset.primaryURL
                    } else {
                        canvasURL = nil
                    }

                    if let res = await lyricsTask, res.isSynced {
                        syncedLines = res.lines
                    } else {
                        syncedLines = []
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .offset(y: dragOffsetY)
        .scaleEffect(dragOffsetY > 0 ? (1.0 - min(0.05, dragOffsetY / 4000.0)) : 1.0)
        .animation(.interactiveSpring(response: 0.32, dampingFraction: 0.86), value: dragOffsetY)
        .sheet(isPresented: $showEqualizer) {
            EqualizerSheet()
        }
        .alert("New Playlist", isPresented: $showNewPlaylistAlert) {
            TextField("Playlist Name", text: $newPlaylistName)
            Button("Cancel", role: .cancel) { newPlaylistName = "" }
            Button("Create & Add") {
                guard let track = player.currentTrack else { return }
                let trimmed = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                let stored = track.isOnline ? library.addOnlineTrack(track) : track
                _ = library.createPlaylist(name: trimmed, initialTrackIDs: [stored.id])
                newPlaylistName = ""
                showToast("Added to \(trimmed)")
            }
        }
        .overlay(alignment: .top) {
            if let toastMessage {
                Text(toastMessage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .liquidGlassCapsule()
                    .padding(.top, 56)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .gesture(
            DragGesture(minimumDistance: 20)
                .onChanged { value in
                    if value.translation.height > 0 && abs(value.translation.height) > abs(value.translation.width) {
                        dragOffsetY = value.translation.height
                    }
                }
                .onEnded { value in
                    if value.translation.height > 110 || value.predictedEndTranslation.height > 240 {
                        if isFullTabMode {
                            dragOffsetY = 0
                            switchMode(to: .artwork)
                        } else {
                            dismiss()
                        }
                    } else {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                            dragOffsetY = 0
                        }
                    }
                }
        )
    }

    // MARK: - Top Header

    @ViewBuilder
    private func topHeader(track: Track) -> some View {
        VStack(spacing: 10) {
            Capsule()
                .fill(Color.white.opacity(0.4))
                .frame(width: 38, height: 5)
                .padding(.top, 6)

            if isFullTabMode {
                // LastWave-style Mini Track Header in Full-Screen Lyrics & Queue
                HStack(spacing: 12) {
                    Button {
                        Haptics.light()
                        switchMode(to: .artwork)
                    } label: {
                        glassCircleIcon("chevron.left", size: 15, weight: .bold)
                    }
                    .buttonStyle(SurPressScaleButtonStyle())

                    ArtworkView(track: track, cornerRadius: isFullTabMode ? 8 : 16)
                        .frame(width: 42, height: 42)
                        .matchedGeometryEffect(id: "nowPlayingArtwork", in: artworkNamespace, isSource: isFullTabMode)
                        .compositingGroup()
                        .shadow(color: .black.opacity(0.3), radius: 6, y: 2)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    }

                    Spacer()

                    Button {
                        Haptics.medium()
                        let stored = track.isOnline ? library.addOnlineTrack(track) : track
                        library.toggleFavorite(trackID: stored.id)
                    } label: {
                        let fav = library.favoriteTracks.contains(where: { $0.id == track.id || ($0.videoId != nil && $0.videoId == track.videoId) })
                        glassCircleIcon(fav ? "star.fill" : "star", size: 15, tint: fav ? palette.primary : .white)
                    }
                    .buttonStyle(SurPressScaleButtonStyle())
                }
            } else {
                // Clean Apple Music iOS 26/27: grabber only, no extra top circles
                EmptyView()
            }
        }
    }

    // MARK: - Full Controls (Artwork & Video)

    @ViewBuilder
    private func fullNowPlayingControls(track: Track) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
            }

            Spacer()

            Button {
                Haptics.medium()
                let stored = track.isOnline ? library.addOnlineTrack(track) : track
                library.toggleFavorite(trackID: stored.id)
            } label: {
                let fav = library.favoriteTracks.contains(where: { $0.id == track.id || ($0.videoId != nil && $0.videoId == track.videoId) })
                Image(systemName: fav ? "star.fill" : "star")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(fav ? palette.primary : .white)
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.85))

            Menu {
                // Add to Playlist submenu (Apple Music style)
                Menu {
                    Button {
                        newPlaylistName = ""
                        showNewPlaylistAlert = true
                    } label: {
                        Label("New Playlist...", systemImage: "plus")
                    }

                    if !library.playlists.isEmpty {
                        Divider()
                        ForEach(library.playlists) { playlist in
                            Button {
                                Haptics.light()
                                let stored = track.isOnline ? library.addOnlineTrack(track) : track
                                library.addTrack(stored.id, toPlaylist: playlist.id)
                                showToast("Added to \(playlist.name)")
                            } label: {
                                Label(playlist.name, systemImage: "music.note.list")
                            }
                        }
                    }
                } label: {
                    Label("Add to a Playlist", systemImage: "text.badge.plus")
                }

                if track.isOnline {
                    let isAlreadyDownloaded = library.downloadedTracks.contains(where: { $0.videoId == track.videoId })
                    if isAlreadyDownloaded {
                        Label("Downloaded", systemImage: "checkmark.circle.fill")
                    } else {
                        Button {
                            guard !isDownloadingTrack else { return }
                            Haptics.light()
                            isDownloadingTrack = true
                            Task {
                                await library.downloadTrack(track)
                                isDownloadingTrack = false
                                showToast("Downloaded for Offline")
                            }
                        } label: {
                            Label(isDownloadingTrack ? "Downloading..." : "Download", systemImage: "arrow.down.circle")
                        }
                    }
                }

                Divider()

                Button {
                    Haptics.light()
                    showEqualizer = true
                } label: {
                    Label(EqualizerEngine.shared.isEnabled ? "Equalizer (On)" : "Equalizer", systemImage: "slider.vertical.3")
                }

                Button {
                    Haptics.selection()
                    player.toggleShuffle()
                } label: {
                    Label(player.isShuffled ? "Shuffle: On" : "Shuffle: Off", systemImage: "shuffle")
                }

                Button {
                    Haptics.selection()
                    player.cycleRepeatMode()
                } label: {
                    let repText = player.repeatMode == .off ? "Repeat: Off" : (player.repeatMode == .all ? "Repeat: All" : "Repeat: One")
                    Label(repText, systemImage: player.repeatMode == .one ? "repeat.1" : "repeat")
                }

                Menu {
                    Button("Off") { player.setSleepTimer(minutes: nil) }
                    Button("End of Track") { player.setStopAfterCurrentTrack() }
                    ForEach([15, 30, 45, 60], id: \.self) { mins in
                        Button("\(mins) minutes") { player.setSleepTimer(minutes: mins) }
                    }
                    Divider()
                    ForEach([0.75, 1.0, 1.25, 1.5], id: \.self) { rate in
                        Button("Speed \(rate, specifier: "%.2gx")") {
                            player.playbackRate = Float(rate)
                        }
                    }
                } label: {
                    Label("Sleep Timer & Speed", systemImage: "moon.zzz")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.85))
        }

        transportControls
    }

    // MARK: - Shared Apple Music Transport (Artwork, Video, Lyrics & Queue)

    private var transportControls: some View {
        VStack(spacing: 12) {
            NowPlayingSeekBarRow(player: player, palette: palette)

            // Clean Apple Music 3-button transport (shared across Now Playing & Lyrics)
            HStack(spacing: 48) {
                Button {
                    Haptics.light()
                    player.playPrevious()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .contentShape(Circle())
                }
                .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.86))

                Button {
                    Haptics.medium()
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        if player.isLoadingStream {
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(1.15)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 42, weight: .bold))
                                .foregroundStyle(.white)
                                .offset(x: player.isPlaying ? 0 : 2)
                        }
                    }
                    .frame(width: 64, height: 64)
                    .contentShape(Circle())
                }
                .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.86))

                Button {
                    Haptics.light()
                    player.playNext()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .contentShape(Circle())
                }
                .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.86))
            }
            .padding(.vertical, 6)
        }
    }

    // MARK: - Bottom Apple Music iOS 27.3 Icon Row

    private var bottomIconRow: some View {
        HStack {
            Button {
                Haptics.selection()
                switchMode(to: (mode == .lyrics) ? .artwork : .lyrics)
            } label: {
                Image(systemName: mode == .lyrics ? "quote.bubble.fill" : "quote.bubble")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(mode == .lyrics ? .white : .white.opacity(0.76))
                    .frame(width: 44, height: 34)
                    .background(mode == .lyrics ? Color.white.opacity(0.22) : Color.clear, in: Capsule())
            }

            Spacer()

            Button {
                Haptics.selection()
                switchMode(to: (mode == .video) ? .artwork : .video)
            } label: {
                Image(systemName: mode == .video ? "play.tv.fill" : "play.tv")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(mode == .video ? .white : .white.opacity(0.76))
                    .frame(width: 44, height: 34)
                    .background(mode == .video ? Color.white.opacity(0.22) : Color.clear, in: Capsule())
            }

            Spacer()

            AudioRoutePickerButton()

            Spacer()

            Button {
                Haptics.selection()
                switchMode(to: (mode == .queue) ? .artwork : .queue)
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(mode == .queue ? .white : .white.opacity(0.76))
                    .frame(width: 44, height: 34)
                    .background(mode == .queue ? Color.white.opacity(0.22) : Color.clear, in: Capsule())
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }

    private func switchMode(to targetMode: NowPlayingMode) {
        modeTransitionTask?.cancel()
        isModeTransitioning = true
        withAnimation(modeTransitionAnimation) {
            mode = targetMode
            lyricsImmersive = false
        }
        if targetMode == .lyrics {
            restartImmersiveTimer()
        } else {
            cancelImmersiveTimer()
        }
        let delayNs: UInt64 = reduceMotion ? 240_000_000 : 510_000_000
        modeTransitionTask = Task {
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled else { return }
            isModeTransitioning = false
        }
    }

    private func restartImmersiveTimer() {
        immersiveTimerTask?.cancel()
        guard mode == .lyrics else {
            immersiveTimerTask = nil
            return
        }
        immersiveTimerTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, mode == .lyrics, !lyricsImmersive else { return }
            withAnimation(modeTransitionAnimation) {
                lyricsImmersive = true
            }
        }
    }

    private func cancelImmersiveTimer() {
        immersiveTimerTask?.cancel()
        immersiveTimerTask = nil
    }

    private func showToast(_ text: String) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
            toastMessage = text
        }
        Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            withAnimation(.easeOut(duration: 0.25)) {
                toastMessage = nil
            }
        }
    }

    // MARK: - Helpers

    private func glassCircleIcon(_ systemName: String, size: CGFloat, weight: Font.Weight = .semibold, tint: Color = .white, diameter: CGFloat = 36) -> some View {
        Image(systemName: systemName)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(tint)
            .frame(width: diameter, height: diameter)
            .liquidGlassCircle()
    }

    private func qualityBadge(for track: Track) -> some View {
        let label = track.isOnline ? "AAC 256k" : track.url.pathExtension.uppercased()
        return Text(EqualizerEngine.shared.isEnabled ? "\(label) · EQ" : label)
            .font(.system(size: 10, weight: .bold))
            .tracking(0.4)
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(.white.opacity(0.16), in: Capsule())
    }

    private func artworkStage(track: Track, size: CGFloat) -> some View {
        ArtworkView(track: track, cornerRadius: isFullTabMode ? 8 : 16)
            .frame(width: size, height: size)
            .matchedGeometryEffect(id: "nowPlayingArtwork", in: artworkNamespace, isSource: !isFullTabMode)
            .compositingGroup()
            .scaleEffect(player.isPlaying ? 1.0 : 0.88)
            .shadow(color: .black.opacity(player.isPlaying ? 0.5 : 0.28), radius: player.isPlaying ? 24 : 12, y: player.isPlaying ? 14 : 6)
            .animation(.spring(response: 0.42, dampingFraction: 0.78), value: player.isPlaying)
    }

    private func queueStage(current: Track) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Playing Next")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                    Text("\(player.upNext.count) upcoming tracks")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                }
                Spacer()

                Button {
                    Haptics.selection()
                    player.toggleShuffle()
                } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(player.isShuffled ? .black : .white)
                        .frame(width: 34, height: 30)
                        .background(player.isShuffled ? Color.white : Color.white.opacity(0.16), in: Capsule())
                }

                Button {
                    Haptics.selection()
                    player.cycleRepeatMode()
                } label: {
                    Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(player.repeatMode == .off ? .white : .black)
                        .frame(width: 34, height: 30)
                        .background(player.repeatMode == .off ? Color.white.opacity(0.16) : Color.white, in: Capsule())
                }

                if !player.upNext.isEmpty {
                    Button("Clear") {
                        Haptics.light()
                        player.clearQueue()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.white.opacity(0.16), in: Capsule())
                }
            }

            HStack(spacing: 12) {
                ArtworkView(track: current, cornerRadius: 8)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(current.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(palette.primary)
                        .lineLimit(1)
                    Text(current.artist)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                Spacer()
                Text("NOW")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(palette.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(palette.primary.opacity(0.18), in: Capsule())
            }
            .padding(10)
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            if player.upNext.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "text.line.first.and.arrowtriangle.forward")
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.55))
                    Text("Up Next is empty")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Use Play Next from any track menu to build your queue.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 6) {
                        ForEach(Array(player.upNext.enumerated()), id: \.element.id) { idx, item in
                            HStack(spacing: 12) {
                                Button {
                                    Haptics.light()
                                    player.jumpToQueuedTrack(item)
                                } label: {
                                    HStack(spacing: 12) {
                                        ArtworkView(track: item, cornerRadius: 8)
                                            .frame(width: 44, height: 44)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Text(item.artist)
                                                .font(.caption)
                                                .foregroundStyle(.white.opacity(0.68))
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Haptics.selection()
                                    player.removeFromQueue(at: IndexSet(integer: idx))
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white.opacity(0.55))
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 6)
                            .padding(.horizontal, 10)
                            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
            }
        }
    }
}

/// Isolates `player.currentTime` observation so `NowPlayingSheet` doesn't re-render on every time tick.
private struct NowPlayingSeekBarRow: View {
    @Bindable var player: AudioPlayerEngine
    let palette: ArtworkPalette

    var body: some View {
        WavySeekBar(
            currentTime: player.currentTime,
            duration: player.duration,
            isPlaying: player.isPlaying,
            palette: palette,
            onBeginScrub: { player.beginScrubbing() },
            onEndScrub: { target in player.endScrubbing(at: target) }
        )
    }
}

/// Isolates `player.currentTime` observation for the mini lyric preview pill below artwork.
private struct MiniLyricLinePill: View {
    let track: Track
    @Bindable var player: AudioPlayerEngine
    let syncedLines: [LyricLine]
    var onTap: () -> Void

    private var activeLine: String? {
        guard !syncedLines.isEmpty else { return nil }
        let offsetSec = Double(AppPreferences.shared.lyricsOffsetMs(for: track)) / 1000.0
        let t = player.currentTime + offsetSec
        var current: String?
        for line in syncedLines {
            if let lineTime = line.time, lineTime <= t {
                current = line.text
            } else if line.time != nil {
                break
            }
        }
        let trimmed = current?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    var body: some View {
        if let lyricLine = activeLine {
            Button(action: onTap) {
                HStack(spacing: 6) {
                    Image(systemName: "quote.bubble.fill")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.65))
                    Text(lyricLine)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.94))
                        .lineLimit(1)
                        .id(lyricLine)
                        .transition(.opacity)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(.white.opacity(0.10), in: Capsule())
            }
            .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.96))
            .animation(.easeInOut(duration: 0.22), value: lyricLine)
        }
    }
}
