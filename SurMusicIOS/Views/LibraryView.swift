import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine
    var scrollCollapse: ScrollCollapseModel? = nil

    @State private var showNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var showAudioImporter = false

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ZStack(alignment: .top) {
            // Subtle iOS Liquid Glass ambient header glow matching Home & Stats
            RadialGradient(
                colors: [Color.surAccent.opacity(0.20), .clear],
                center: .topLeading,
                startRadius: 10,
                endRadius: 340
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Pinned Modern Header
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Library")
                            .font(.largeTitle.weight(.bold))
                        Text("\(library.tracks.count) Songs · \(library.playlists.count) Playlists")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        Haptics.light()
                        showAudioImporter = true
                    } label: {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 40, height: 40)
                            .liquidGlassCircle(interactive: true)
                            .contentShape(Circle())
                    }
                    .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.9))

                    Button {
                        Haptics.light()
                        newPlaylistName = ""
                        showNewPlaylistAlert = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Color.surAccent)
                            .frame(width: 40, height: 40)
                            .liquidGlassCircle(interactive: true)
                            .contentShape(Circle())
                    }
                    .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.9))
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 10)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        NonLazyScrollSensor(coordinateSpaceName: "libraryScroll", model: scrollCollapse)

                        LazyVStack(alignment: .leading, spacing: 26) {
                            // 1. 2x2 Quick Access Default iOS Liquid Glass Grid
                            LazyVGrid(columns: columns, spacing: 12) {
                                NavigationLink {
                                    TrackCollectionListView(title: "Favorites", tracks: library.favoriteTracks, library: library, player: player)
                                } label: {
                                    libraryTile(
                                        title: "Favorites",
                                        count: library.favoriteTracks.count,
                                        icon: "heart.fill",
                                        tint: Color.surAccent
                                    )
                                }
                                .buttonStyle(SurPressScaleButtonStyle())

                                NavigationLink {
                                    TrackCollectionListView(title: "Downloaded", tracks: library.downloadedTracks, library: library, player: player)
                                } label: {
                                    libraryTile(
                                        title: "Downloaded",
                                        count: library.downloadedTracks.count,
                                        icon: "arrow.down.circle.fill",
                                        tint: Color.surAccent
                                    )
                                }
                                .buttonStyle(SurPressScaleButtonStyle())

                                NavigationLink {
                                    TrackCollectionListView(title: "Recently Played", tracks: library.recentlyPlayed, library: library, player: player)
                                } label: {
                                    libraryTile(
                                        title: "History",
                                        count: library.recentlyPlayed.count,
                                        icon: "clock.fill",
                                        tint: Color.surAccent
                                    )
                                }
                                .buttonStyle(SurPressScaleButtonStyle())

                                NavigationLink {
                                    TrackCollectionListView(title: "All Songs", tracks: library.tracks, library: library, player: player)
                                } label: {
                                    libraryTile(
                                        title: "All Songs",
                                        count: library.tracks.count,
                                        icon: "music.note",
                                        tint: Color.surAccent
                                    )
                                }
                                .buttonStyle(SurPressScaleButtonStyle())
                            }
                            .padding(.horizontal, 16)

                            // 2. Followed Artists Shelf
                            if !library.followedArtists.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text("Followed Artists")
                                        .font(.title3.weight(.bold))
                                        .padding(.horizontal, 16)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 14) {
                                            ForEach(library.followedArtists) { artist in
                                                NavigationLink {
                                                    ArtistDetailView(artist: artist, library: library, player: player)
                                                } label: {
                                                    VStack(spacing: 8) {
                                                        ArtworkView(artworkURL: artist.artworkURL, cornerRadius: 44, symbolName: "person.fill")
                                                            .frame(width: 86, height: 86)
                                                            .clipShape(Circle())
                                                            .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
                                                        Text(artist.name)
                                                            .font(.caption.weight(.semibold))
                                                            .foregroundStyle(.primary)
                                                            .lineLimit(1)
                                                    }
                                                    .frame(width: 88)
                                                }
                                                .buttonStyle(SurPressScaleButtonStyle())
                                            }
                                        }
                                        .padding(.horizontal, 16)
                                    }
                                }
                            }

                            // 3. Playlists Section (Liquid Glass Cards)
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("Playlists")
                                        .font(.title3.weight(.bold))
                                    Spacer()
                                    Button {
                                        Haptics.light()
                                        newPlaylistName = ""
                                        showNewPlaylistAlert = true
                                    } label: {
                                        Label("New", systemImage: "plus")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .liquidGlassCapsule(interactive: true)
                                            .foregroundStyle(Color.surAccent)
                                    }
                                    .buttonStyle(SurPressScaleButtonStyle())
                                }
                                .padding(.horizontal, 16)

                                if library.playlists.isEmpty {
                                    VStack(spacing: 10) {
                                        Image(systemName: "music.note.list")
                                            .font(.title2)
                                            .foregroundStyle(Color.surAccent)
                                        Text("No playlists yet")
                                            .font(.subheadline.weight(.semibold))
                                        Text("Create a playlist or import audio files from the Files app.")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(.center)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 28)
                                    .padding(.horizontal)
                                    .liquidGlass(cornerRadius: 22)
                                    .padding(.horizontal, 16)
                                } else {
                                    VStack(spacing: 10) {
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
                                                HStack(spacing: 14) {
                                                    playlistCover(playlist)
                                                    VStack(alignment: .leading, spacing: 3) {
                                                        Text(playlist.name)
                                                            .font(.subheadline.weight(.semibold))
                                                            .foregroundStyle(.primary)
                                                            .lineLimit(1)
                                                        Text("\(playlist.trackIDs.count) songs")
                                                            .font(.caption)
                                                            .foregroundStyle(.secondary)
                                                    }
                                                    Spacer()
                                                    if let first = playlistTracks.first {
                                                        Button {
                                                            Haptics.light()
                                                            player.play(track: first, in: playlistTracks)
                                                        } label: {
                                                            Image(systemName: "play.fill")
                                                                .font(.system(size: 12, weight: .bold))
                                                                .foregroundStyle(Color.surAccent)
                                                                .frame(width: 32, height: 32)
                                                                .liquidGlassCircle(interactive: true)
                                                        }
                                                        .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.86))
                                                    }
                                                    Image(systemName: "chevron.right")
                                                        .font(.caption.weight(.semibold))
                                                        .foregroundStyle(.tertiary)
                                                }
                                                .padding(10)
                                                .liquidGlass(cornerRadius: 18, interactive: true)
                                            }
                                            .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.98))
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
                                    .padding(.horizontal, 16)
                                }
                            }

                            // 4. Recently Added (Apple Music Library style)
                            if !library.tracks.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text("Recently Added")
                                        .font(.title3.weight(.bold))
                                        .padding(.horizontal, 16)

                                    LazyVGrid(columns: columns, spacing: 14) {
                                        ForEach(Array(library.tracks.prefix(8))) { track in
                                            let isCurrent = player.currentTrack?.id == track.id
                                            Button {
                                                Haptics.light()
                                                player.play(track: track, in: library.tracks)
                                            } label: {
                                                VStack(alignment: .leading, spacing: 7) {
                                                    ArtworkView(track: track, cornerRadius: 16)
                                                        .aspectRatio(1, contentMode: .fit)
                                                        .overlay(alignment: .bottomTrailing) {
                                                            if isCurrent {
                                                                Image(systemName: "waveform")
                                                                    .font(.system(size: 12, weight: .bold))
                                                                    .foregroundStyle(.white)
                                                                    .padding(7)
                                                                    .background(Color.surAccent, in: Circle())
                                                                    .padding(8)
                                                            }
                                                        }
                                                        .shadow(color: .black.opacity(0.18), radius: 8, y: 4)

                                                    Text(track.title)
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(isCurrent ? Color.surAccent : .primary)
                                                        .lineLimit(1)
                                                    Text(track.artist)
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                }
                                            }
                                            .buttonStyle(SurPressScaleButtonStyle())
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }
                        }
                        .padding(.top, 4)
                        .padding(.bottom, player.currentTrack != nil ? 142 : 76)
                    }
                }
                .trackChromeScroll(coordinateSpaceName: "libraryScroll", model: scrollCollapse)
            }
        }
        .background(Color.surSurfaceBackground)
        .toolbar(.hidden, for: .navigationBar)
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

    private func libraryTile(title: String, count: Int, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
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
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
        }
        .padding(14)
        .liquidGlass(cornerRadius: 20, interactive: true)
    }

    @ViewBuilder
    private func playlistCover(_ playlist: Playlist) -> some View {
        if let custom = playlist.customArtworkData {
            ArtworkView(artworkData: custom, cornerRadius: 12)
                .frame(width: 56, height: 56)
        } else if let firstTrack = library.tracks(in: playlist).first {
            ArtworkView(track: firstTrack, cornerRadius: 12)
                .frame(width: 56, height: 56)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.surAccent.opacity(0.15))
                Image(systemName: "music.note.list")
                    .foregroundStyle(Color.surAccent)
            }
            .frame(width: 56, height: 56)
        }
    }
}

struct TrackCollectionListView: View {
    let title: String
    let tracks: [Track]
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine

    var body: some View {
        ScrollView {
            if tracks.isEmpty {
                ContentUnavailableView(
                    "Nothing Here Yet",
                    systemImage: "music.note",
                    description: Text("Songs you add to \(title) will appear here.")
                )
                .padding(.top, 60)
            } else {
                LazyVStack(spacing: 4) {
                    HStack(spacing: 10) {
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
                                .liquidGlassCapsule(interactive: true)
                                .foregroundStyle(Color.surAccent)
                        }
                        .buttonStyle(SurPressScaleButtonStyle())
                    }
                    .padding(.bottom, 12)

                    ForEach(tracks) { track in
                        TrackRowView(track: track, library: library, player: player) {
                            player.play(track: track, in: tracks)
                        }
                    }
                }
                .padding()
                .padding(.bottom, player.currentTrack != nil ? 110 : 20)
            }
        }
        .trackChromeScroll(coordinateSpaceName: "collectionScroll")
        .background(Color.surSurfaceBackground)
        .navigationTitle(title)
    }
}
