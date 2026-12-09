import SwiftUI
import UniformTypeIdentifiers

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case songs = "Songs"
    case albums = "Albums"
    case artists = "Artists"
    case playlists = "Playlists"
    case downloads = "Downloads"
    case favorites = "Favourites"

    var id: String { rawValue }
}

enum LibrarySortOrder: String, CaseIterable {
    case recent = "Recently Added"
    case title = "Title"
    case artist = "Artist"
}

struct LibraryView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine
    var scrollCollapse: ScrollCollapseModel? = nil

    @State private var showNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var showAudioImporter = false
    @State private var selectedFilter: LibraryFilter = .all
    @State private var sortOrder: LibrarySortOrder = .recent
    @State private var filterText: String = ""
    @State private var palette: ArtworkPalette = .fallback

    private let columns = [
        GridItem(.flexible(), spacing: SurTokens.Spacing.sm),
        GridItem(.flexible(), spacing: SurTokens.Spacing.sm)
    ]

    private var filteredSongs: [Track] {
        var base: [Track]
        switch selectedFilter {
        case .downloads: base = library.downloadedTracks
        case .favorites: base = library.favoriteTracks
        default: base = library.tracks
        }
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            base = base.filter {
                $0.title.localizedCaseInsensitiveContains(q) ||
                $0.artist.localizedCaseInsensitiveContains(q) ||
                $0.album.localizedCaseInsensitiveContains(q)
            }
        }
        switch sortOrder {
        case .recent: return base
        case .title: return base.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .artist: return base.sorted { $0.artist.localizedCaseInsensitiveCompare($1.artist) == .orderedAscending }
        }
    }

    private var libraryAlbums: [(title: String, artist: String, tracks: [Track])] {
        var grouped: [String: (title: String, artist: String, tracks: [Track])] = [:]
        for t in library.tracks {
            let albumName = t.album.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !albumName.isEmpty, albumName != "Unknown Album" else { continue }
            let key = albumName.lowercased() + "::" + t.artist.lowercased()
            if var existing = grouped[key] {
                existing.tracks.append(t)
                grouped[key] = existing
            } else {
                grouped[key] = (albumName, t.artist, [t])
            }
        }
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        let list = grouped.values.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        if q.isEmpty { return list }
        return list.filter { $0.title.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        ZStack(alignment: .top) {
            SurAmbientPaletteBackground(palette: palette)

            VStack(spacing: 0) {
                // Pinned Header + Search/Sort + Filter Chips
                VStack(spacing: SurTokens.Spacing.sm) {
                    HStack(alignment: .center, spacing: SurTokens.Spacing.sm) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Library")
                                .font(SurTokens.TypeScale.pageTitle)
                            Text("\(library.tracks.count) Songs · \(library.playlists.count) Playlists")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        SurRoundIconButton(
                            systemName: "folder.badge.plus",
                            size: 40,
                            iconSize: 16,
                            accessibilityLabel: "Import Audio"
                        ) {
                            showAudioImporter = true
                        }

                        SurRoundIconButton(
                            systemName: "plus",
                            size: 40,
                            iconSize: 17,
                            tint: SurTokens.Colors.accent,
                            accessibilityLabel: "New Playlist"
                        ) {
                            newPlaylistName = ""
                            showNewPlaylistAlert = true
                        }
                    }

                    // Filter Search + Sort Pill
                    HStack(spacing: SurTokens.Spacing.xs) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            TextField("Filter your library...", text: $filterText)
                                .font(.subheadline)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            if !filterText.isEmpty {
                                Button {
                                    filterText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(SurTokens.Colors.surfaceElevated(colorScheme), in: Capsule())

                        Menu {
                            ForEach(LibrarySortOrder.allCases, id: \.self) { order in
                                Button {
                                    Haptics.selection()
                                    sortOrder = order
                                } label: {
                                    HStack {
                                        Text(order.rawValue)
                                        if sortOrder == order {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(SurTokens.Colors.accent)
                                .frame(width: 40, height: 40)
                                .background(SurTokens.Colors.surfaceElevated(colorScheme), in: Circle())
                        }
                        .accessibilityLabel("Sort Library")
                    }

                    // Quick Filter Pill Chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: SurTokens.Spacing.xs) {
                            ForEach(LibraryFilter.allCases) { filter in
                                SurPillChip(
                                    title: filter.rawValue,
                                    isSelected: selectedFilter == filter
                                ) {
                                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                        selectedFilter = filter
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, SurTokens.Spacing.page)
                .padding(.top, 6)
                .padding(.bottom, SurTokens.Spacing.sm)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        NonLazyScrollSensor(coordinateSpaceName: "libraryScroll", model: scrollCollapse)

                        LazyVStack(alignment: .leading, spacing: SurTokens.Spacing.lg) {
                            switch selectedFilter {
                            case .all:
                                allLibraryContent
                            case .songs, .downloads, .favorites:
                                songsListContent(tracks: filteredSongs)
                            case .albums:
                                albumsGridContent
                            case .artists:
                                artistsSectionContent
                            case .playlists:
                                playlistsGridContent
                            }
                        }
                        .padding(.top, 6)
                        .padding(.bottom, player.currentTrack != nil ? 142 : 76)
                    }
                }
                .trackChromeScroll(coordinateSpaceName: "libraryScroll", model: scrollCollapse)
            }
        }
        .background(SurTokens.Colors.surfaceBase)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: player.currentTrack?.id) {
            if let track = player.currentTrack {
                palette = await ArtworkPaletteExtractor.shared.palette(for: track)
            }
        }
        .alert("New Playlist", isPresented: $showNewPlaylistAlert) {
            TextField("Playlist name", text: $newPlaylistName)
            Button("Create") {
                _ = library.createPlaylist(name: newPlaylistName)
            }
            Button("Cancel", role: .cancel) {}
        }
        .fileImporter(
            isPresented: $showAudioImporter,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                library.importSecurityScopedURLs(urls)
            }
        }
    }

    @ViewBuilder
    private var allLibraryContent: some View {
        // Quick Access 2x2 Grid
        LazyVGrid(columns: columns, spacing: SurTokens.Spacing.sm) {
            NavigationLink {
                TrackCollectionListView(title: "Favourites", tracks: library.favoriteTracks, library: library, player: player)
            } label: {
                libraryTile(title: "Favourites", count: library.favoriteTracks.count, icon: "heart.fill", tint: SurTokens.Colors.accent)
            }
            .buttonStyle(SurPressScaleButtonStyle())

            NavigationLink {
                TrackCollectionListView(title: "Downloaded", tracks: library.downloadedTracks, library: library, player: player)
            } label: {
                libraryTile(title: "Downloaded", count: library.downloadedTracks.count, icon: "arrow.down.circle.fill", tint: SurTokens.Colors.accent)
            }
            .buttonStyle(SurPressScaleButtonStyle())

            NavigationLink {
                TrackCollectionListView(title: "Recently Played", tracks: library.recentlyPlayed, library: library, player: player)
            } label: {
                libraryTile(title: "History", count: library.recentlyPlayed.count, icon: "clock.fill", tint: SurTokens.Colors.accent)
            }
            .buttonStyle(SurPressScaleButtonStyle())

            NavigationLink {
                TrackCollectionListView(title: "All Songs", tracks: library.tracks, library: library, player: player)
            } label: {
                libraryTile(title: "All Songs", count: library.tracks.count, icon: "music.note", tint: SurTokens.Colors.accent)
            }
            .buttonStyle(SurPressScaleButtonStyle())
        }
        .padding(.horizontal, SurTokens.Spacing.page)

        if !library.followedArtists.isEmpty {
            artistsSectionContent
        }

        playlistsGridContent

        if !filteredSongs.isEmpty {
            VStack(alignment: .leading, spacing: SurTokens.Spacing.sm) {
                SurSectionHeader(title: "Songs", subtitle: "\(filteredSongs.count) tracks")
                    .padding(.horizontal, SurTokens.Spacing.page)
                songsListContent(tracks: Array(filteredSongs.prefix(12)))
            }
        }
    }

    @ViewBuilder
    private func songsListContent(tracks: [Track]) -> some View {
        if tracks.isEmpty {
            SurEmptyState(
                icon: "music.note",
                title: "No Songs Found",
                message: filterText.isEmpty
                    ? "Import audio files or save online songs to build your library."
                    : "Try a different filter.",
                actionTitle: filterText.isEmpty ? "Import Audio" : nil
            ) {
                showAudioImporter = true
            }
        } else {
            LazyVStack(spacing: 4) {
                ForEach(tracks) { track in
                    LibrarySongRow(track: track, library: library, player: player) {
                        player.play(track: track, in: tracks)
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            Haptics.medium()
                            let stored = track.isOnline ? library.addOnlineTrack(track) : track
                            library.toggleFavorite(trackID: stored.id)
                        } label: {
                            Label("Favourite", systemImage: "heart.fill")
                        }
                        .tint(.pink)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            Haptics.light()
                            library.removeTrack(id: track.id)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        Button {
                            Haptics.light()
                            player.appendToQueue(track)
                        } label: {
                            Label("Queue", systemImage: "text.append")
                        }
                        .tint(SurTokens.Colors.accent)
                    }
                }
            }
            .padding(.horizontal, SurTokens.Spacing.page)
        }
    }

    @ViewBuilder
    private var albumsGridContent: some View {
        let albums = libraryAlbums
        if albums.isEmpty {
            SurEmptyState(
                icon: "square.stack",
                title: "No Albums Yet",
                message: "Songs with album metadata will group here automatically."
            )
        } else {
            LazyVGrid(columns: columns, spacing: SurTokens.Spacing.md) {
                ForEach(albums, id: \.title) { item in
                    NavigationLink {
                        TrackCollectionListView(title: item.title, tracks: item.tracks, library: library, player: player)
                    } label: {
                        SurCoverCard(
                            title: item.title,
                            subtitle: item.artist,
                            artworkURL: item.tracks.first?.artworkURL,
                            artworkData: item.tracks.first?.artworkData,
                            size: 164
                        )
                    }
                    .buttonStyle(SurPressScaleButtonStyle())
                }
            }
            .padding(.horizontal, SurTokens.Spacing.page)
        }
    }

    @ViewBuilder
    private var artistsSectionContent: some View {
        if library.followedArtists.isEmpty {
            SurEmptyState(
                icon: "person.2",
                title: "No Followed Artists",
                message: "Follow artists from their page to see them here."
            )
        } else {
            VStack(alignment: .leading, spacing: SurTokens.Spacing.sm) {
                SurSectionHeader(title: "Followed Artists")
                    .padding(.horizontal, SurTokens.Spacing.page)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(library.followedArtists) { artist in
                            NavigationLink {
                                ArtistDetailView(artist: artist, library: library, player: player)
                            } label: {
                                VStack(spacing: 8) {
                                    ArtworkView(artworkURL: artist.artworkURL, cornerRadius: 44, symbolName: "person.fill")
                                        .frame(width: 88, height: 88)
                                        .clipShape(Circle())
                                        .shadow(color: .black.opacity(0.16), radius: 8, y: 4)
                                    Text(artist.name)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(width: 92)
                            }
                            .buttonStyle(SurPressScaleButtonStyle())
                        }
                    }
                    .padding(.horizontal, SurTokens.Spacing.page)
                }
            }
        }
    }

    @ViewBuilder
    private var playlistsGridContent: some View {
        VStack(alignment: .leading, spacing: SurTokens.Spacing.sm) {
            SurSectionHeader(title: "Playlists", subtitle: "\(library.playlists.count) collections", seeAllTitle: "New") {
                newPlaylistName = ""
                showNewPlaylistAlert = true
            }
            .padding(.horizontal, SurTokens.Spacing.page)

            if library.playlists.isEmpty {
                SurSurfaceCard {
                    SurEmptyState(
                        icon: "music.note.list",
                        title: "No Playlists Yet",
                        message: "Create a playlist or import audio files to organize your music.",
                        actionTitle: "Create Playlist"
                    ) {
                        newPlaylistName = ""
                        showNewPlaylistAlert = true
                    }
                }
                .padding(.horizontal, SurTokens.Spacing.page)
            } else {
                LazyVGrid(columns: columns, spacing: SurTokens.Spacing.md) {
                    ForEach(library.playlists) { playlist in
                        let playlistTracks = library.tracks(in: playlist)
                        NavigationLink {
                            TrackCollectionListView(
                                title: playlist.name,
                                tracks: playlistTracks,
                                library: library,
                                player: player
                            )
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                playlistGridCover(playlist, tracks: playlistTracks)
                                Text(playlist.name)
                                    .font(SurTokens.TypeScale.rowTitle)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text("\(playlist.trackIDs.count) songs")
                                    .font(SurTokens.TypeScale.rowSubtitle)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(SurPressScaleButtonStyle())
                        .contextMenu {
                            if let first = playlistTracks.first {
                                Button {
                                    player.play(track: first, in: playlistTracks)
                                } label: {
                                    Label("Play", systemImage: "play.fill")
                                }
                            }
                            Button(role: .destructive) {
                                library.deletePlaylist(id: playlist.id)
                            } label: {
                                Label("Delete Playlist", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.horizontal, SurTokens.Spacing.page)
            }
        }
    }

    private func libraryTile(title: String, count: Int, icon: String, tint: Color) -> some View {
        SurSurfaceCard(cornerRadius: SurTokens.Radius.card) {
            VStack(alignment: .leading, spacing: SurTokens.Spacing.sm) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 36, height: 36)
                        .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    Spacer()
                    Text("\(count)")
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(.primary)
                }
                Text(title)
                    .font(SurTokens.TypeScale.rowTitle)
                    .foregroundStyle(.primary)
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private func playlistGridCover(_ playlist: Playlist, tracks: [Track]) -> some View {
        if let custom = playlist.customArtworkData {
            ArtworkView(artworkData: custom, cornerRadius: SurTokens.Radius.md)
                .aspectRatio(1, contentMode: .fit)
                .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
        } else if let firstTrack = tracks.first {
            ArtworkView(track: firstTrack, cornerRadius: SurTokens.Radius.md)
                .aspectRatio(1, contentMode: .fit)
                .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: SurTokens.Radius.md, style: .continuous)
                    .fill(SurTokens.Colors.accent.opacity(0.14))
                Image(systemName: "music.note.list")
                    .font(.title)
                    .foregroundStyle(SurTokens.Colors.accent)
            }
            .aspectRatio(1, contentMode: .fit)
        }
    }
}

private struct LibrarySongRow: View {
    let track: Track
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine
    var onPlay: () -> Void

    private var isCurrent: Bool {
        guard let cur = player.currentTrack else { return false }
        if let a = cur.videoId, let b = track.videoId { return a == b }
        return cur.id == track.id
    }

    var body: some View {
        Button {
            Haptics.light()
            onPlay()
        } label: {
            HStack(spacing: SurTokens.Spacing.sm) {
                ArtworkView(track: track, cornerRadius: SurTokens.Radius.sm)
                    .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(SurTokens.TypeScale.rowTitle)
                        .foregroundStyle(isCurrent ? SurTokens.Colors.accent : .primary)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(SurTokens.TypeScale.rowSubtitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if track.duration > 0 {
                    Text(track.formattedDuration)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Menu {
                    Button {
                        player.playNextInQueue(track)
                    } label: {
                        Label("Play Next", systemImage: "text.insert")
                    }
                    Button {
                        player.appendToQueue(track)
                    } label: {
                        Label("Add to Queue", systemImage: "text.append")
                    }
                    Button {
                        let stored = track.isOnline ? library.addOnlineTrack(track) : track
                        library.toggleFavorite(trackID: stored.id)
                    } label: {
                        Label("Favourite", systemImage: "heart")
                    }
                    if track.isOnline {
                        Button {
                            Task { await library.downloadTrack(track) }
                        } label: {
                            Label("Download Offline", systemImage: "arrow.down.circle")
                        }
                    }
                    Divider()
                    Button(role: .destructive) {
                        library.removeTrack(id: track.id)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.98))
    }
}

struct TrackCollectionListView: View {
    let title: String
    let tracks: [Track]
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine

    private var totalDurationText: String {
        let total = tracks.reduce(0) { $0 + max(0, $1.duration) }
        let mins = Int(total / 60)
        if mins >= 60 {
            return "\(mins / 60)h \(mins % 60)m"
        }
        return "\(mins) min"
    }

    var body: some View {
        ScrollView {
            if tracks.isEmpty {
                SurEmptyState(
                    icon: "music.note",
                    title: "Nothing Here Yet",
                    message: "Songs you add to \(title) will appear here."
                )
                .padding(.top, 40)
            } else {
                LazyVStack(spacing: 8) {
                    // Playlist / Collection Header
                    VStack(spacing: SurTokens.Spacing.sm) {
                        if let first = tracks.first {
                            ArtworkView(track: first, cornerRadius: SurTokens.Radius.card)
                                .frame(width: 176, height: 176)
                                .shadow(color: .black.opacity(0.20), radius: 14, y: 7)
                        }

                        Text(title)
                            .font(.title2.weight(.bold))
                            .multilineTextAlignment(.center)

                        Text("\(tracks.count) songs · \(totalDurationText)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        HStack(spacing: SurTokens.Spacing.sm) {
                            Button {
                                Haptics.light()
                                player.play(track: tracks[0], in: tracks)
                            } label: {
                                Label("Play", systemImage: "play.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(SurTokens.Colors.accent, in: Capsule())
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
                                    .padding(.vertical, 12)
                                    .background(SurTokens.Colors.accent.opacity(0.15), in: Capsule())
                                    .foregroundStyle(SurTokens.Colors.accent)
                            }
                            .buttonStyle(SurPressScaleButtonStyle())
                        }
                        .padding(.top, 4)
                    }
                    .padding(.bottom, SurTokens.Spacing.md)

                    ForEach(tracks) { track in
                        LibrarySongRow(track: track, library: library, player: player) {
                            player.play(track: track, in: tracks)
                        }
                    }
                }
                .padding(.horizontal, SurTokens.Spacing.page)
                .padding(.top, SurTokens.Spacing.sm)
                .padding(.bottom, player.currentTrack != nil ? 120 : 28)
            }
        }
        .trackChromeScroll(coordinateSpaceName: "collectionScroll")
        .background(SurTokens.Colors.surfaceBase)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
