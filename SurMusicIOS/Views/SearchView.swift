import SwiftUI

enum SearchFilterScope: String, CaseIterable {
    case all = "All"
    case songs = "Songs"
    case artists = "Artists"
    case albums = "Albums"
    case videos = "Videos"
    case playlists = "Playlists"
}

struct SearchView: View {
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine

    @State private var query = ""
    @State private var songs: [Track] = []
    @State private var artists: [LastWaveOnlineService.OnlineArtist] = []
    @State private var albums: [LastWaveOnlineService.OnlineAlbum] = []
    @State private var videos: [Track] = []
    @State private var playlists: [LastWaveOnlineService.OnlinePlaylist] = []
    @State private var suggestions: [String] = []
    @State private var recommendedTracks: [Track] = []
    @State private var scope: SearchFilterScope = .all
    @State private var isSearching = false
    @State private var hasSubmittedSearch = false
    @State private var suggestionTask: Task<Void, Never>?
    @State private var voiceRecognizer = VoiceSearchRecognizer()
    @FocusState private var isSearchFocused: Bool

    private let quickTags = ["Arijit Singh", "The Weeknd", "Lofi Chill", "Bollywood Hits", "Pritam", "Diljit Dosanjh"]

    private let browseCategories: [(title: String, subtitle: String, icon: String, color: Color, query: String)] = [
        ("Top Charts", "Global hits right now", "chart.line.uptrend.xyaxis", Color(red: 124/255, green: 92/255, blue: 255/255), "top hits 2026"),
        ("Chill & Lofi", "Soft beats & focus", "moon.stars.fill", Color(red: 0/255, green: 210/255, blue: 184/255), "chill lofi beats"),
        ("Workout", "High energy tempo", "flame.fill", Color(red: 255/255, green: 107/255, blue: 53/255), "workout energy hits"),
        ("Focus", "Instrumental flow", "brain.head.profile", Color(red: 59/255, green: 130/255, blue: 246/255), "deep focus instrumental"),
        ("Indie & Alt", "Fresh alternative", "guitars.fill", Color(red: 236/255, green: 72/255, blue: 153/255), "indie alternative"),
        ("Late Night", "Moody R&B & soul", "sparkles", Color(red: 139/255, green: 92/255, blue: 246/255), "late night rnb")
    ]

    private let gridColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ZStack(alignment: .top) {
            SurAmbientPaletteBackground(palette: .fallback)

            VStack(spacing: 0) {
                // Modern iOS Liquid Glass Search Bar (opens keyboard only when tapped)
                HStack(spacing: 10) {
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.surAccent)

                        TextField("Songs, artists, albums, lyrics...", text: $query)
                            .focused($isSearchFocused)
                            .submitLabel(.search)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .onChange(of: query) { _, newValue in
                                handleQueryChange(newValue)
                            }
                            .onSubmit {
                                Task { await performSearch(query) }
                            }

                        if !query.isEmpty {
                            Button {
                                Haptics.selection()
                                query = ""
                                songs = []
                                artists = []
                                albums = []
                                suggestions = []
                                hasSubmittedSearch = false
                                scope = .all
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            Haptics.light()
                            isSearchFocused = false
                            voiceRecognizer.toggleListening { transcript in
                                query = transcript
                            } onCommit: {
                                Task { await performSearch(query) }
                            }
                        } label: {
                            Image(systemName: voiceRecognizer.isListening ? "mic.fill" : "mic")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(voiceRecognizer.isListening ? Color.surAccent : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .liquidGlassCapsule()
                }
                .padding(.horizontal, SurTokens.Spacing.page)
                .padding(.top, 8)
                .padding(.bottom, 10)

                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        if voiceRecognizer.isListening {
                            HStack(spacing: 12) {
                                SurMusicLoaderView(title: "", compact: true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Listening...")
                                        .font(.subheadline.weight(.bold))
                                    Text(voiceRecognizer.liveTranscript.isEmpty ? "Say a song or artist name" : voiceRecognizer.liveTranscript)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Stop") {
                                    voiceRecognizer.stopListening()
                                }
                                .font(.caption.weight(.semibold))
                            }
                            .padding()
                            .liquidGlass(cornerRadius: 18)
                            .padding(.horizontal, 16)
                        }

                        if let err = voiceRecognizer.errorMessage {
                            HStack {
                                Text(err)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Settings") {
                                    voiceRecognizer.openPrivacySettings()
                                }
                                .font(.caption.weight(.semibold))
                            }
                            .padding()
                            .liquidGlass(cornerRadius: 14)
                            .padding(.horizontal, 16)
                        }

                        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            // Recent Searches
                            if !library.recentSearches.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Text("Recent")
                                            .font(.headline)
                                        Spacer()
                                        Button("Clear") {
                                            library.clearRecentSearches()
                                        }
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.surAccent)
                                    }
                                    .padding(.horizontal, 16)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 8) {
                                            ForEach(library.recentSearches, id: \.self) { term in
                                                Button {
                                                    Haptics.selection()
                                                    query = term
                                                    isSearchFocused = false
                                                    Task { await performSearch(term) }
                                                } label: {
                                                    HStack(spacing: 6) {
                                                        Image(systemName: "clock")
                                                            .font(.caption2)
                                                            .foregroundStyle(.secondary)
                                                        Text(term)
                                                            .font(.subheadline.weight(.medium))
                                                    }
                                                    .padding(.horizontal, 14)
                                                    .padding(.vertical, 8)
                                                    .liquidGlassCapsule()
                                                }
                                                .buttonStyle(SurPressScaleButtonStyle())
                                            }
                                        }
                                        .padding(.horizontal, 16)
                                    }
                                }
                            }

                            // Quick Suggestions
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Trending Searches")
                                    .font(.headline)
                                    .padding(.horizontal, 16)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(quickTags, id: \.self) { tag in
                                            Button {
                                                Haptics.selection()
                                                query = tag
                                                isSearchFocused = false
                                                Task { await performSearch(tag) }
                                            } label: {
                                                HStack(spacing: 5) {
                                                    Image(systemName: "sparkles")
                                                        .font(.caption2)
                                                        .foregroundStyle(Color.surAccent)
                                                    Text(tag)
                                                        .font(.subheadline.weight(.medium))
                                                }
                                                .padding(.horizontal, 13)
                                                .padding(.vertical, 8)
                                                .liquidGlassCapsule()
                                            }
                                            .buttonStyle(SurPressScaleButtonStyle())
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }

                            // Recommended For You (shown immediately when opening Search)
                            if !recommendedTracks.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("Recommended for You")
                                        .font(.title3.weight(.bold))
                                        .padding(.horizontal, 16)

                                    VStack(spacing: 4) {
                                        ForEach(Array(recommendedTracks.prefix(6))) { track in
                                            TrackRowView(track: track, library: library, player: player) {
                                                isSearchFocused = false
                                                player.play(track: track, in: recommendedTracks)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }

                            // Explore Moods & Genres Grid
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Browse Moods & Genres")
                                    .font(.title3.weight(.bold))
                                    .padding(.horizontal, 16)

                                LazyVGrid(columns: gridColumns, spacing: 12) {
                                    ForEach(browseCategories, id: \.title) { cat in
                                        Button {
                                            Haptics.light()
                                            query = cat.query
                                            isSearchFocused = false
                                            Task { await performSearch(cat.query) }
                                        } label: {
                                            ZStack(alignment: .bottomLeading) {
                                                LinearGradient(
                                                    colors: [cat.color.opacity(0.75), cat.color.opacity(0.28)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                                Image(systemName: cat.icon)
                                                    .font(.system(size: 30, weight: .bold))
                                                    .foregroundStyle(.white.opacity(0.24))
                                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                                                    .padding(12)

                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(cat.title)
                                                        .font(.subheadline.weight(.bold))
                                                        .foregroundStyle(.white)
                                                    Text(cat.subtitle)
                                                        .font(.caption2)
                                                        .foregroundStyle(.white.opacity(0.78))
                                                }
                                                .padding(13)
                                            }
                                            .frame(height: 94)
                                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
                                            )
                                        }
                                        .buttonStyle(SurPressScaleButtonStyle())
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        } else if !hasSubmittedSearch && !suggestions.isEmpty {
                            // Live YouTube Music-style autocomplete suggestions while typing
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(suggestions, id: \.self) { item in
                                    HStack(spacing: 12) {
                                        Button {
                                            Haptics.selection()
                                            query = item
                                            isSearchFocused = false
                                            Task { await performSearch(item) }
                                        } label: {
                                            HStack(spacing: 12) {
                                                Image(systemName: "magnifyingglass")
                                                    .font(.system(size: 14, weight: .semibold))
                                                    .foregroundStyle(.secondary)
                                                Text(item)
                                                    .font(.subheadline.weight(.medium))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Spacer()
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            query = item
                                        } label: {
                                            Image(systemName: "arrow.up.left")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                                .frame(width: 28, height: 28)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .liquidGlass(cornerRadius: 14)
                                }
                            }
                            .padding(.horizontal, 16)
                        } else if isSearching {
                            VStack(spacing: 10) {
                                ForEach(0..<6, id: \.self) { _ in
                                    ShimmerSkeletonRow()
                                }
                            }
                            .padding(.horizontal, 16)
                        } else {
                            // Filter scope pills
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(SearchFilterScope.allCases, id: \.self) { item in
                                        let active = scope == item
                                        Button {
                                            Haptics.selection()
                                            scope = item
                                        } label: {
                                            Text(item.rawValue)
                                                .font(.caption.weight(.semibold))
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 7)
                                                .background(active ? Color.surAccent : Color.primary.opacity(0.08), in: Capsule())
                                                .foregroundStyle(active ? .white : .primary)
                                        }
                                        .buttonStyle(SurPressScaleButtonStyle())
                                    }
                                }
                                .padding(.horizontal, 16)
                            }

                            // Top Result Glass Hero Card
                            if scope == .all, let topSong = songs.first {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("Top Result")
                                        .font(.title3.weight(.bold))
                                        .padding(.horizontal, 16)

                                    Button {
                                        Haptics.light()
                                        isSearchFocused = false
                                        player.play(track: topSong, in: [topSong])
                                    } label: {
                                        HStack(spacing: 14) {
                                            ArtworkView(track: topSong, cornerRadius: 14)
                                                .frame(width: 68, height: 68)
                                                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)

                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(topSong.title)
                                                    .font(.headline.weight(.bold))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Text(topSong.artist)
                                                    .font(.subheadline)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                                Text("Song")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(Color.surAccent)
                                            }
                                            Spacer()
                                            Image(systemName: "play.fill")
                                                .font(.system(size: 16, weight: .bold))
                                                .foregroundStyle(.white)
                                                .frame(width: 42, height: 42)
                                                .background(Color.surAccent, in: Circle())
                                        }
                                        .padding(14)
                                        .liquidGlass(cornerRadius: 20)
                                    }
                                    .buttonStyle(SurPressScaleButtonStyle())
                                    .padding(.horizontal, 16)
                                }
                            }

                            if (scope == .all || scope == .artists), !artists.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("Artists")
                                        .font(.title3.weight(.bold))
                                        .padding(.horizontal, 16)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 14) {
                                            ForEach(artists) { artist in
                                                NavigationLink {
                                                    ArtistDetailView(artist: artist, library: library, player: player)
                                                } label: {
                                                    VStack(spacing: 8) {
                                                        ArtworkView(artworkURL: artist.artworkURL, cornerRadius: 46, symbolName: "person.fill")
                                                            .frame(width: 92, height: 92)
                                                            .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
                                                        Text(artist.name)
                                                            .font(.caption.weight(.semibold))
                                                            .lineLimit(1)
                                                            .foregroundStyle(.primary)
                                                    }
                                                    .frame(width: 92)
                                                }
                                                .buttonStyle(SurPressScaleButtonStyle())
                                            }
                                        }
                                        .padding(.horizontal, 16)
                                    }
                                }
                            }

                            if (scope == .all || scope == .albums), !albums.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("Albums")
                                        .font(.title3.weight(.bold))
                                        .padding(.horizontal, 16)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 12) {
                                            ForEach(albums) { album in
                                                NavigationLink {
                                                    AlbumDetailView(album: album, library: library, player: player)
                                                } label: {
                                                    VStack(alignment: .leading, spacing: 6) {
                                                        ArtworkView(artworkURL: album.artworkURL, cornerRadius: 14, symbolName: "square.stack")
                                                            .frame(width: 132, height: 132)
                                                            .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                                                        Text(album.title)
                                                            .font(.caption.weight(.semibold))
                                                            .foregroundStyle(.primary)
                                                            .lineLimit(1)
                                                        Text(album.subtitle)
                                                            .font(.caption2)
                                                            .foregroundStyle(.secondary)
                                                            .lineLimit(1)
                                                    }
                                                    .frame(width: 132)
                                                }
                                                .buttonStyle(SurPressScaleButtonStyle())
                                            }
                                        }
                                        .padding(.horizontal, 16)
                                    }
                                }
                            }

                            if (scope == .all || scope == .songs), !songs.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("Songs")
                                        .font(.title3.weight(.bold))
                                        .padding(.horizontal, 16)

                                    VStack(spacing: 4) {
                                        ForEach(songs) { track in
                                            TrackRowView(track: track, library: library, player: player) {
                                                isSearchFocused = false
                                                player.play(track: track, in: [track])
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }

                            if (scope == .all || scope == .videos), !videos.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("Videos")
                                        .font(.title3.weight(.bold))
                                        .padding(.horizontal, 16)

                                    VStack(spacing: 4) {
                                        ForEach(videos) { track in
                                            TrackRowView(track: track, library: library, player: player) {
                                                isSearchFocused = false
                                                player.play(track: track, in: [track])
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }

                            if (scope == .all || scope == .playlists), !playlists.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("Playlists")
                                        .font(.title3.weight(.bold))
                                        .padding(.horizontal, 16)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 12) {
                                            ForEach(playlists) { pl in
                                                Button {
                                                    Haptics.light()
                                                    Task {
                                                        let tracks = await LastWaveOnlineService.shared.fetchPlaylistTracks(playlistId: pl.id)
                                                        if let first = tracks.first {
                                                            player.play(track: first, in: tracks)
                                                        }
                                                    }
                                                } label: {
                                                    VStack(alignment: .leading, spacing: 6) {
                                                        ArtworkView(artworkURL: pl.artworkURL, cornerRadius: 14, symbolName: "music.note.list")
                                                            .frame(width: 132, height: 132)
                                                            .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                                                        Text(pl.title)
                                                            .font(.caption.weight(.semibold))
                                                            .foregroundStyle(.primary)
                                                            .lineLimit(1)
                                                        Text(pl.subtitle)
                                                            .font(.caption2)
                                                            .foregroundStyle(.secondary)
                                                            .lineLimit(1)
                                                    }
                                                    .frame(width: 132)
                                                }
                                                .buttonStyle(SurPressScaleButtonStyle())
                                            }
                                        }
                                        .padding(.horizontal, 16)
                                    }
                                }
                            }

                            if artists.isEmpty && albums.isEmpty && songs.isEmpty && videos.isEmpty && playlists.isEmpty {
                                ContentUnavailableView.search(text: query)
                                    .padding(.top, 40)
                            }
                        }
                    }
                    .padding(.top, 4)
                    .padding(.bottom, player.currentTrack != nil ? 136 : 36)
                }
                .scrollDismissesKeyboard(.interactively)
                .trackChromeScroll(coordinateSpaceName: "searchScroll")
            }
        }
        .background(Color.surSurfaceBackground)
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if recommendedTracks.isEmpty {
                let rec = await LastWaveOnlineService.shared.fetchPersonalizedRecommendations(from: library.recentlyPlayed)
                if !rec.tracks.isEmpty {
                    recommendedTracks = rec.tracks
                } else if let charts = try? await LastWaveOnlineService.shared.fetchBrowseTracks(browseId: "FEmusic_charts") {
                    recommendedTracks = charts
                }
            }
        }
    }

    private func handleQueryChange(_ newValue: String) {
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        suggestionTask?.cancel()
        if trimmed.isEmpty {
            suggestions = []
            hasSubmittedSearch = false
            return
        }
        hasSubmittedSearch = false
        suggestionTask = Task {
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }
            let fetched = await LastWaveOnlineService.shared.fetchSearchSuggestions(query: trimmed)
            guard !Task.isCancelled else { return }
            suggestions = fetched
        }
    }

    private func performSearch(_ term: String) async {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        suggestionTask?.cancel()
        hasSubmittedSearch = true
        isSearching = true
        library.recordSearch(trimmed)
        async let allTask = LastWaveOnlineService.shared.searchAll(query: trimmed)
        async let albumsTask = LastWaveOnlineService.shared.searchAlbums(query: trimmed, limit: 10)
        async let videosTask = LastWaveOnlineService.shared.searchVideos(query: trimmed, limit: 12)
        async let playlistsTask = LastWaveOnlineService.shared.searchPlaylists(query: trimmed, limit: 10)

        do {
            let results = try await allTask
            artists = results.artists
            songs = results.songs
        } catch {
            songs = []
            artists = []
        }
        albums = await albumsTask
        videos = await videosTask
        playlists = await playlistsTask
        isSearching = false
    }
}

struct AlbumDetailView: View {
    let album: LastWaveOnlineService.OnlineAlbum
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine

    @State private var tracks: [Track] = []
    @State private var isLoading = true

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                ArtworkView(artworkURL: album.artworkURL, cornerRadius: 18, symbolName: "square.stack")
                    .frame(width: 210, height: 210)
                    .shadow(color: .black.opacity(0.3), radius: 18, y: 10)
                    .padding(.top, 12)

                VStack(spacing: 4) {
                    Text(album.title)
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                    Text(album.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal)

                if !tracks.isEmpty {
                    HStack(spacing: 12) {
                        Button {
                            Haptics.light()
                            player.play(track: tracks[0], in: tracks)
                        } label: {
                            Label("Play", systemImage: "play.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Color.surAccent, in: Capsule())
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(SurPressScaleButtonStyle())

                        Button {
                            Haptics.light()
                            player.playAll(tracks: tracks, shuffled: true)
                        } label: {
                            Label("Shuffle", systemImage: "shuffle")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .liquidGlassCapsule()
                        }
                        .buttonStyle(SurPressScaleButtonStyle())
                    }
                    .padding(.horizontal, 20)
                }

                if isLoading {
                    SurMusicLoaderView(title: "Loading Album...", compact: true)
                        .padding(.top, 20)
                } else {
                    VStack(spacing: 4) {
                        ForEach(tracks) { track in
                            TrackRowView(track: track, library: library, player: player) {
                                player.play(track: track, in: tracks)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, player.currentTrack != nil ? 136 : 36)
        }
        .trackChromeScroll(coordinateSpaceName: "albumScroll")
        .background(Color.surSurfaceBackground)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            isLoading = true
            tracks = await LastWaveOnlineService.shared.fetchAlbumTracks(album: album, artistName: album.subtitle)
            isLoading = false
        }
    }
}
