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
    var isPresented: Bool = true
    var containerHeight: CGFloat = 852
    var topSafeArea: CGFloat = 0
    var bottomSafeArea: CGFloat = 0
    var onDismiss: (() -> Void)? = nil
    var onDragProgressChange: ((CGFloat) -> Void)? = nil
    var onOpenArtist: ((LastWaveOnlineService.OnlineArtist) -> Void)? = nil

    @State private var mode: NowPlayingMode = .artwork
    @State private var lyricsImmersive = false
    @State private var lyricsAtTop = true
    @State private var queueAtTop = true
    @State private var immersiveTimerTask: Task<Void, Never>?
    @State private var isModeTransitioning = false
    @State private var modeTransitionTask: Task<Void, Never>?
    @State private var showEqualizer = false
    @State private var showSleepTimer = false
    @State private var showMixDetail = false
    @State private var queueSavedNotice = false
    @State private var canvasURL: URL?
    @State private var palette: ArtworkPalette = .fallback
    @State private var dragOffsetY: CGFloat = 0
    @State private var isDownloadingTrack = false
    @State private var showDownloadedTick = false
    @State private var showNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var toastMessage: String?
    @State private var syncedLines: [LyricLine] = []
    @State private var lyricsResult: LyricsResult?
    @State private var showShareLyrics = false
    @State private var selectedArtistSheet: LastWaveOnlineService.OnlineArtist?
    @State private var selectedAlbumSheet: LastWaveOnlineService.OnlineAlbum?
    @State private var artistChoices: [LastWaveOnlineService.OnlineArtist] = []
    @State private var artistChoicesSeedName: String = ""
    @State private var showArtistChooser = false
    @State private var lyricsOffsetVersion: Int = 0
    @State private var historyHapticArmed: Bool = true
    @State private var currentSongHeaderMinY: CGFloat = 0
    @State private var wasInHistory: Bool = false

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
                    // Top Bar: Visible in all modes (including full-screen Lyrics, matching Apple Music)
                    topHeader(track: track)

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
                            isScrolledToTop: $lyricsAtTop,
                            isTransitioning: isModeTransitioning,
                            offsetVersion: lyricsOffsetVersion,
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
                .padding(.top, topSafeArea)
                .padding(.bottom, bottomSafeArea)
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

                    if let res = await lyricsTask {
                        lyricsResult = res
                        syncedLines = res.isSynced ? res.lines : []
                    } else {
                        lyricsResult = nil
                        syncedLines = []
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: dragOffsetY > 0 ? min(44, 16 + dragOffsetY * 0.14) : 0,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: dragOffsetY > 0 ? min(44, 16 + dragOffsetY * 0.14) : 0,
                style: .continuous
            )
        )
        .offset(y: dragOffsetY)
        .scaleEffect(dragOffsetY > 0 ? (1.0 - min(0.06, dragOffsetY / 3200.0)) : 1.0, anchor: .bottom)
        .animation(.interactiveSpring(response: 0.32, dampingFraction: 0.86), value: dragOffsetY)
        .onChange(of: isPresented) { _, presented in
            if presented {
                dragOffsetY = 0
                onDragProgressChange?(0)
            } else {
                cancelImmersiveTimer()
            }
        }
        .sheet(isPresented: $showEqualizer) {
            EqualizerSheet()
        }
        .sheet(isPresented: $showSleepTimer) {
            SleepTimerSheet(player: player)
        }
        .sheet(isPresented: $showMixDetail) {
            MixDetailSheet(player: player)
        }
        .sheet(isPresented: $showShareLyrics) {
            if let track = player.currentTrack, let lyricsResult {
                LyricShareCardView(track: track, lyrics: lyricsResult)
            }
        }
        .sheet(item: $selectedArtistSheet) { artist in
            NavigationStack {
                ArtistDetailView(artist: artist, library: library, player: player)
            }
        }
        .sheet(item: $selectedAlbumSheet) { album in
            NavigationStack {
                AlbumDetailView(album: album, library: library, player: player)
            }
        }
        .sheet(isPresented: $showArtistChooser) {
            NavigationStack {
                List(artistChoices) { candidate in
                    Button {
                        Haptics.light()
                        showArtistChooser = false
                        Task {
                            await LastWaveOnlineService.shared.cacheVerifiedArtistSelection(candidate, for: artistChoicesSeedName)
                        }
                        if let onOpenArtist {
                            onOpenArtist(candidate)
                        } else {
                            selectedArtistSheet = candidate
                        }
                    } label: {
                        HStack(spacing: 12) {
                            ArtworkView(artworkURL: candidate.artworkURL, cornerRadius: 24, symbolName: "person.fill")
                                .frame(width: 48, height: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(candidate.name)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                if !candidate.subtitle.isEmpty {
                                    Text(candidate.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .navigationTitle("Choose Artist")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showArtistChooser = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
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
                    let inHeader = value.startLocation.y < 110
                    let canDismissFromScroll: Bool = {
                        switch mode {
                        case .artwork, .video: return true
                        case .lyrics: return inHeader || lyricsAtTop
                        case .queue: return inHeader || queueAtTop
                        }
                    }()
                    guard canDismissFromScroll else { return }
                    if value.translation.height > 0 && abs(value.translation.height) > abs(value.translation.width) {
                        dragOffsetY = value.translation.height
                        let progress = min(1, max(0, value.translation.height / max(320, containerHeight * 0.45)))
                        onDragProgressChange?(progress)
                    }
                }
                .onEnded { value in
                    let inHeader = value.startLocation.y < 110
                    let canDismissFromScroll: Bool = {
                        switch mode {
                        case .artwork, .video: return true
                        case .lyrics: return inHeader || lyricsAtTop
                        case .queue: return inHeader || queueAtTop
                        }
                    }()
                    if canDismissFromScroll && (value.translation.height > 110 || value.predictedEndTranslation.height > 240) {
                        dragOffsetY = 0
                        if let onDismiss {
                            onDismiss()
                        } else {
                            dismiss()
                        }
                    } else {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                            dragOffsetY = 0
                            onDragProgressChange?(0)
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

            if mode == .lyrics {
                // Apple Music-style Track Header in Lyrics (no back chevron, 60pt artwork + title/artist + star & 3-dot)
                HStack(spacing: 12) {
                    ArtworkView(track: track, cornerRadius: 10)
                        .frame(width: 60, height: 60)
                        .matchedGeometryEffect(id: "nowPlayingArtwork", in: artworkNamespace, isSource: mode == .lyrics)
                        .compositingGroup()
                        .shadow(color: .black.opacity(0.32), radius: 8, y: 3)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Button {
                            openArtistPage(for: track)
                        } label: {
                            Text(track.artist)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.72))
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    favoriteAndMenuButtons(track: track, plainGlyphs: false)
                }
            } else {
                // Artwork, Video & Queue: grabber only at top (Queue puts current song inside the scrolling list)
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
                Button {
                    openArtistPage(for: track)
                } label: {
                    Text(track.artist)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }

            Spacer()

            favoriteAndMenuButtons(track: track, plainGlyphs: false)
        }

        transportControls
    }

    // MARK: - Shared Header Action Buttons (Star + Three-Dot)

    @ViewBuilder
    private func favoriteAndMenuButtons(track: Track, plainGlyphs: Bool = false) -> some View {
        HStack(spacing: plainGlyphs ? 18 : 12) {
            Button {
                Haptics.medium()
                let stored = track.isOnline ? library.addOnlineTrack(track) : track
                library.toggleFavorite(trackID: stored.id)
            } label: {
                let fav = library.favoriteTracks.contains(where: { $0.id == track.id || ($0.videoId != nil && $0.videoId == track.videoId) })
                Image(systemName: fav ? "star.fill" : "star")
                    .font(.system(size: plainGlyphs ? 19 : 16, weight: .semibold))
                    .foregroundStyle(fav ? palette.primary : .white)
                    .frame(width: 34, height: 34)
                    .background(plainGlyphs ? Color.clear : Color.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.85))

            Menu {
                // Add to Playlist
                Menu {
                    Button {
                        restartImmersiveTimer()
                        newPlaylistName = ""
                        showNewPlaylistAlert = true
                    } label: {
                        Label("New Playlist...", systemImage: "plus")
                    }

                    if !library.playlists.isEmpty {
                        Divider()
                        ForEach(library.playlists) { playlist in
                            Button {
                                restartImmersiveTimer()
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
                    Label("Add to Playlist", systemImage: "text.badge.plus")
                }

                // Add to Library / Remove from Library
                let libraryTrack = library.tracks.first(where: {
                    $0.id == track.id || (track.videoId != nil && $0.videoId == track.videoId)
                })
                if let libraryTrack {
                    Button(role: .destructive) {
                        restartImmersiveTimer()
                        Haptics.light()
                        library.removeTrack(id: libraryTrack.id)
                        showToast("Removed from Library")
                    } label: {
                        Label("Remove from Library", systemImage: "trash")
                    }
                } else if track.isOnline {
                    Button {
                        restartImmersiveTimer()
                        Haptics.light()
                        _ = library.addOnlineTrack(track)
                        showToast("Added to Library")
                    } label: {
                        Label("Add to Library", systemImage: "plus")
                    }
                }

                // Download
                if track.isOnline {
                    let isAlreadyDownloaded = library.downloadedTracks.contains(where: { $0.videoId == track.videoId })
                    if isAlreadyDownloaded {
                        Label("Downloaded", systemImage: "checkmark.circle.fill")
                    } else {
                        Button {
                            restartImmersiveTimer()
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

                // Play Next / Add to Queue
                Button {
                    restartImmersiveTimer()
                    Haptics.light()
                    player.playNextInQueue(track)
                    showToast("Playing Next")
                } label: {
                    Label("Play Next", systemImage: "text.insert")
                }

                Button {
                    restartImmersiveTimer()
                    Haptics.light()
                    player.appendToQueue(track)
                    showToast("Added to Queue")
                } label: {
                    Label("Add to Queue", systemImage: "text.append")
                }

                Divider()

                // Go to Artist / Show Album
                if !track.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        restartImmersiveTimer()
                        openArtistPage(for: track)
                    } label: {
                        Label("Go to Artist", systemImage: "music.mic")
                    }
                }

                let trimmedAlbum = track.album.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedAlbum.isEmpty && trimmedAlbum != "Unknown Album" {
                    Button {
                        restartImmersiveTimer()
                        Haptics.light()
                        Task {
                            let albums = (try? await LastWaveOnlineService.shared.searchAlbums(query: "\(trimmedAlbum) \(track.artist)", limit: 1)) ?? []
                            if let album = albums.first {
                                selectedAlbumSheet = album
                            } else {
                                showToast("Album page unavailable")
                            }
                        }
                    } label: {
                        Label("Show Album", systemImage: "square.stack")
                    }
                }

                Divider()

                // Video / Artwork Toggle (only when video exists)
                if hasVideo(for: track) {
                    Button {
                        restartImmersiveTimer()
                        Haptics.selection()
                        switchMode(to: (mode == .video) ? .artwork : .video)
                    } label: {
                        Label(
                            mode == .video ? "Show Artwork" : "Show Video",
                            systemImage: mode == .video ? "photo" : "play.tv"
                        )
                    }
                }

                // Share Song
                let shareItem: String = {
                    if let vid = track.videoId, !vid.isEmpty {
                        return "https://music.youtube.com/watch?v=\(vid)"
                    }
                    return "\(track.title) — \(track.artist)"
                }()
                ShareLink(item: shareItem, subject: Text(track.title), message: Text("\(track.title) — \(track.artist)")) {
                    Label("Share Song", systemImage: "square.and.arrow.up")
                }

                // Lyrics-specific actions
                if mode == .lyrics {
                    if let lyricsResult, !lyricsResult.lines.isEmpty {
                        Button {
                            restartImmersiveTimer()
                            Haptics.light()
                            showShareLyrics = true
                        } label: {
                            Label("Share Lyrics", systemImage: "quote.bubble")
                        }
                    }

                    Menu {
                        let currentMs = Int(AppPreferences.shared.lyricsOffsetMs(for: track))
                        Text("Current: \(currentMs >= 0 ? "+" : "")\(currentMs) ms")
                        Divider()
                        ForEach([-1000, -500, -250, 0, 250, 500, 1000], id: \.self) { ms in
                            Button {
                                restartImmersiveTimer()
                                Haptics.selection()
                                if ms == 0 {
                                    AppPreferences.shared.setLyricsOffsetMs(0, for: track)
                                } else {
                                    let next = AppPreferences.shared.lyricsOffsetMs(for: track) + Double(ms)
                                    AppPreferences.shared.setLyricsOffsetMs(next, for: track)
                                }
                                lyricsOffsetVersion += 1
                            } label: {
                                if ms == 0 {
                                    Text("Reset (0 ms)")
                                } else {
                                    Text("\(ms > 0 ? "+" : "")\(ms) ms")
                                }
                            }
                        }
                    } label: {
                        Label("Lyrics Timing Offset", systemImage: "timer")
                    }

                    Menu {
                        ForEach([
                            ("", "Off"),
                            ("en", "English"),
                            ("hi", "Hindi"),
                            ("ne", "Nepali"),
                            ("es", "Spanish"),
                            ("ja", "Japanese"),
                            ("ko", "Korean")
                        ], id: \.0) { code, label in
                            Button {
                                restartImmersiveTimer()
                                Haptics.selection()
                                AppPreferences.shared.lyricsTranslationLanguage = code
                            } label: {
                                if AppPreferences.shared.lyricsTranslationLanguage == code {
                                    Label(label, systemImage: "checkmark")
                                } else {
                                    Text(label)
                                }
                            }
                        }
                    } label: {
                        Label("Translate Lyrics", systemImage: "character.bubble")
                    }

                    Button {
                        restartImmersiveTimer()
                        Haptics.selection()
                        AppPreferences.shared.lyricsRomanizeEnabled.toggle()
                    } label: {
                        Label(
                            AppPreferences.shared.lyricsRomanizeEnabled ? "Hide Romanization" : "Show Romanization",
                            systemImage: "textformat.abc"
                        )
                    }
                }

                Divider()

                Button {
                    restartImmersiveTimer()
                    Haptics.light()
                    showEqualizer = true
                } label: {
                    Label(EqualizerEngine.shared.isEnabled ? "Equalizer (On)" : "Equalizer", systemImage: "slider.vertical.3")
                }

                Button {
                    restartImmersiveTimer()
                    Haptics.light()
                    showSleepTimer = true
                } label: {
                    Label(
                        player.isSleepTimerActive ? "Sleep Timer (On)" : "Sleep Timer",
                        systemImage: player.isSleepTimerActive ? "moon.zzz.fill" : "moon.zzz"
                    )
                }

                Button {
                    restartImmersiveTimer()
                    Haptics.light()
                    showMixDetail = true
                } label: {
                    Label("Automix & BPM", systemImage: "waveform.path.ecg")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: plainGlyphs ? 19 : 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(plainGlyphs ? Color.clear : Color.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.85))
            .simultaneousGesture(
                TapGesture().onEnded {
                    restartImmersiveTimer()
                }
            )
        }
    }

    // MARK: - Shared Apple Music Transport (Artwork, Video, Lyrics & Queue)

    private var transportControls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                NowPlayingMixBadge(player: player) {
                    restartImmersiveTimer()
                    Haptics.light()
                    showMixDetail = true
                }
                NowPlayingSleepTimerPill(player: player) {
                    restartImmersiveTimer()
                    Haptics.light()
                    showSleepTimer = true
                }
            }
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

    // MARK: - Bottom Apple Music 3-Icon Row

    private var bottomIconRow: some View {
        HStack {
            Button {
                Haptics.selection()
                switchMode(to: (mode == .lyrics) ? .artwork : .lyrics)
            } label: {
                Image(systemName: mode == .lyrics ? "quote.bubble.fill" : "quote.bubble")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(mode == .lyrics ? .white : .white.opacity(0.80))
                    .frame(width: 44, height: 44)
                    .background(mode == .lyrics ? Color.white.opacity(0.24) : Color.clear, in: Circle())
            }
            .accessibilityLabel("Lyrics")

            Spacer()

            AudioRoutePickerButton()

            Spacer()

            Button {
                Haptics.selection()
                switchMode(to: (mode == .queue) ? .artwork : .queue)
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(mode == .queue ? .white : .white.opacity(0.80))
                    .frame(width: 44, height: 44)
                    .background(mode == .queue ? Color.white.opacity(0.24) : Color.clear, in: Circle())
            }
            .accessibilityLabel("Up Next")
        }
        .padding(.horizontal, 26)
        .padding(.top, 2)
        .padding(.bottom, 16)
    }

    private func openArtistPage(for track: Track) {
        let trimmed = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Haptics.light()
        Task {
            let resolution = await LastWaveOnlineService.shared.resolveVerifiedArtist(for: track)
            switch resolution {
            case .resolved(let artist):
                if let onOpenArtist {
                    onOpenArtist(artist)
                } else {
                    selectedArtistSheet = artist
                }
            case .ambiguous(let candidates):
                artistChoicesSeedName = track.artists.first?.name ?? trimmed
                artistChoices = candidates
                showArtistChooser = true
            case .notFound:
                showToast("Artist page unavailable")
            }
        }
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
        if targetMode == .queue {
            player.ensureUpNextPopulatedIfNeeded()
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

    private func hasVideo(for track: Track) -> Bool {
        if let vid = track.videoId, !vid.isEmpty { return true }
        if let custom = AppPreferences.shared.customVideoID(for: track), !custom.isEmpty { return true }
        return false
    }

    private func artworkStage(track: Track, size: CGFloat) -> some View {
        ArtworkView(track: track, cornerRadius: isFullTabMode ? 10 : 16)
            .frame(width: size, height: size)
            .overlay(alignment: .bottomTrailing) {
                if hasVideo(for: track) && mode == .artwork {
                    Button {
                        Haptics.selection()
                        switchMode(to: .video)
                    } label: {
                        Image(systemName: "play.tv")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .liquidGlassCircle()
                    }
                    .buttonStyle(SurPressScaleButtonStyle())
                    .padding(12)
                    .accessibilityLabel("Show Video")
                }
            }
            .matchedGeometryEffect(id: "nowPlayingArtwork", in: artworkNamespace, isSource: !isFullTabMode)
            .compositingGroup()
            .scaleEffect(player.isPlaying ? 1.0 : 0.88)
            .shadow(color: .black.opacity(player.isPlaying ? 0.5 : 0.28), radius: player.isPlaying ? 24 : 12, y: player.isPlaying ? 14 : 6)
            .animation(.spring(response: 0.42, dampingFraction: 0.78), value: player.isPlaying)
    }

    private var historyTracks: [Track] {
        var seen = Set<String>()
        var combined: [Track] = []
        for t in (player.history.reversed() + library.recentlyPlayed) {
            let key = t.videoId ?? t.id.uuidString
            if t.id != player.currentTrack?.id, t.videoId != player.currentTrack?.videoId, seen.insert(key).inserted {
                combined.append(t)
                if combined.count >= 30 { break }
            }
        }
        return combined
    }

    private func queueStage(current: Track) -> some View {
        let historyItems = historyTracks

        return ScrollViewReader { proxy in
            List {
                // 1. History Section (pinned header, scrolls above current song)
                if !historyItems.isEmpty {
                    Section {
                        ForEach(historyItems) { item in
                            Button {
                                Haptics.light()
                                player.play(track: item, in: historyItems)
                            } label: {
                                HStack(spacing: 12) {
                                    ArtworkView(track: item, cornerRadius: 8)
                                        .frame(width: 44, height: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.system(size: 17, weight: .regular))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text(item.artist)
                                            .font(.system(size: 15, weight: .regular))
                                            .foregroundStyle(.white.opacity(0.62))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(.white.opacity(0.08))
                            .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                        }
                    } header: {
                        HStack {
                            Text("History")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(.white)
                            Spacer()
                            Button("Clear") {
                                Haptics.light()
                                player.clearHistory()
                                library.clearRecentlyPlayed()
                            }
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(.white.opacity(0.62))
                        }
                        .padding(.bottom, 4)
                        .textCase(nil)
                        .onAppear {
                            if mode == .queue && historyHapticArmed {
                                historyHapticArmed = false
                                Haptics.light()
                            }
                        }
                        .onDisappear {
                            if mode == .queue {
                                Haptics.selection()
                            }
                            historyHapticArmed = true
                        }
                    }
                }

                // 2. Sticky Current Song Header + 3. Pill Toggles (inside the scrolling list)
                Section {

                    // Equal-width capsule pills: Shuffle, Repeat, Autoplay (Music Haptics omitted)
                    HStack(spacing: 12) {
                        Button {
                            Haptics.selection()
                            player.toggleShuffle()
                        } label: {
                            Image(systemName: "shuffle")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(player.isShuffled ? .black.opacity(0.88) : .white.opacity(0.72))
                                .frame(maxWidth: .infinity)
                                .frame(height: 34)
                                .background(player.isShuffled ? Color.white.opacity(0.78) : Color.white.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(SurPressScaleButtonStyle())
                        .accessibilityLabel("Shuffle")

                        Button {
                            Haptics.selection()
                            player.cycleRepeatMode()
                        } label: {
                            Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.72) : .black.opacity(0.88))
                                .frame(maxWidth: .infinity)
                                .frame(height: 34)
                                .background(player.repeatMode == .off ? Color.white.opacity(0.14) : Color.white.opacity(0.78), in: Capsule())
                        }
                        .buttonStyle(SurPressScaleButtonStyle())
                        .accessibilityLabel("Repeat")

                        Button {
                            Haptics.selection()
                            player.autoPlayRelated.toggle()
                        } label: {
                            Image(systemName: "infinity")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(player.autoPlayRelated ? .black.opacity(0.88) : .white.opacity(0.72))
                                .frame(maxWidth: .infinity)
                                .frame(height: 34)
                                .background(player.autoPlayRelated ? Color.white.opacity(0.78) : Color.white.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(SurPressScaleButtonStyle())
                        .accessibilityLabel("Autoplay")
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                } header: {
                    HStack(spacing: 14) {
                        ArtworkView(track: current, cornerRadius: 10)
                            .frame(width: 66, height: 66)
                            .matchedGeometryEffect(id: "nowPlayingArtwork", in: artworkNamespace, isSource: mode == .queue)
                            .compositingGroup()
                            .shadow(color: .black.opacity(0.32), radius: 8, y: 3)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(current.title)
                                .font(.system(size: 21, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Button {
                                openArtistPage(for: current)
                            } label: {
                                Text(current.artist)
                                    .font(.system(size: 19, weight: .regular))
                                    .foregroundStyle(.white.opacity(0.65))
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)
                        }

                        Spacer()

                        favoriteAndMenuButtons(track: current, plainGlyphs: true)
                    }
                    .padding(.vertical, 6)
                    .textCase(nil)
                    .id("currentSongQueueRow")
                    .background {
                        GeometryReader { g in
                            let minY = g.frame(in: .named("upNextList")).minY
                            Color.clear
                                .onChange(of: minY) { oldY, newY in
                                    currentSongHeaderMinY = newY
                                    guard mode == .queue, !historyItems.isEmpty else { return }
                                    if newY > 24 && !wasInHistory {
                                        wasInHistory = true
                                        Haptics.light()
                                    } else if wasInHistory && newY <= 8 && oldY > newY {
                                        wasInHistory = false
                                        Haptics.medium()
                                        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                                            proxy.scrollTo("currentSongQueueRow", anchor: .top)
                                        }
                                    }
                                }
                        }
                    }
                }

                // 4. Continue Playing Section + 5. Queue Rows
                Section {
                    if player.upNext.isEmpty {
                        VStack(spacing: 6) {
                            Text("Up Next is empty")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.85))
                            Text("Use Play Next or Add to Queue from any song menu.")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    } else {
                        ForEach(player.upNext) { item in
                            Button {
                                Haptics.light()
                                player.jumpToQueuedTrack(item)
                            } label: {
                                HStack(spacing: 12) {
                                    ArtworkView(track: item, cornerRadius: 8)
                                        .frame(width: 44, height: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.system(size: 17, weight: .regular))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text(item.artist)
                                            .font(.system(size: 15, weight: .regular))
                                            .foregroundStyle(.white.opacity(0.62))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "line.3.horizontal")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.36))
                                }
                                .frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(.white.opacity(0.08))
                            .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                        }
                        .onDelete { offsets in
                            Haptics.selection()
                            player.removeFromQueue(at: offsets)
                        }
                        .onMove { source, destination in
                            Haptics.selection()
                            player.moveQueue(from: source, to: destination)
                        }
                    }
                } header: {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Continue Playing")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(.white)
                            if !current.artist.isEmpty {
                                Text("From \(current.artist)")
                                    .font(.system(size: 16, weight: .regular))
                                    .foregroundStyle(.white.opacity(0.62))
                            }
                        }
                        Spacer()
                        if !player.upNext.isEmpty {
                            Button {
                                Haptics.selection()
                                let allTracks = [current] + player.upNext
                                library.saveQueueAsPlaylist(name: "\(current.title) Radio", tracks: allTracks)
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                    queueSavedNotice = true
                                }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                                    withAnimation { queueSavedNotice = false }
                                }
                            } label: {
                                Label(queueSavedNotice ? "Saved" : "Save", systemImage: queueSavedNotice ? "checkmark" : "text.badge.plus")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.9))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(.white.opacity(0.14), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 4)
                    .textCase(nil)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .coordinateSpace(name: "upNextList")
            .modifier(ScrollAtTopObserver(isAtTop: $queueAtTop))
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: 0.03),
                        .init(color: .black, location: 0.90),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .onAppear {
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    proxy.scrollTo("currentSongQueueRow", anchor: .top)
                }
            }
            .onChange(of: mode) { _, newMode in
                if newMode == .queue {
                    historyHapticArmed = false
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 40_000_000)
                        var tx = Transaction()
                        tx.disablesAnimations = true
                        withTransaction(tx) {
                            proxy.scrollTo("currentSongQueueRow", anchor: .top)
                        }
                        try? await Task.sleep(nanoseconds: 140_000_000)
                        historyHapticArmed = true
                    }
                }
            }
        }
    }
}

/// Tracks whether a ScrollView or List is scrolled to its top edge (uses iOS 18+ `onScrollGeometryChange`).
struct ScrollAtTopObserver: ViewModifier {
    @Binding var isAtTop: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentOffset.y <= -geo.contentInsets.top + 6
            } action: { _, newValue in
                isAtTop = newValue
            }
        } else {
            content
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
                Text(lyricLine)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                    .id(lyricLine)
                    .transition(.opacity)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.black.opacity(0.22), in: Capsule())
            }
            .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.96))
            .animation(.easeInOut(duration: 0.22), value: lyricLine)
        }
    }
}
