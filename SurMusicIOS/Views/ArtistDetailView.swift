import SwiftUI

struct ArtistDetailView: View {
    let artist: LastWaveOnlineService.OnlineArtist
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine

    @State private var topSongs: [Track] = []
    @State private var relatedArtists: [LastWaveOnlineService.OnlineArtist] = []
    @State private var isLoading = true

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                // LastWave-style Hero Artwork Banner
                ZStack(alignment: .bottom) {
                    ArtworkView(artworkURL: artist.artworkURL, cornerRadius: 0, symbolName: "person.fill")
                        .frame(height: 290)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .overlay(
                            LinearGradient(
                                colors: [.clear, Color.surSurfaceBackground.opacity(0.65), Color.surSurfaceBackground],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    VStack(spacing: 12) {
                        Text(artist.name)
                            .font(.largeTitle.weight(.bold))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)

                        HStack(spacing: 10) {
                            Button {
                                Haptics.medium()
                                library.toggleFollowArtist(artist)
                            } label: {
                                let following = library.isFollowingArtist(artist)
                                Label(following ? "Following" : "Follow", systemImage: following ? "checkmark" : "plus")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 10)
                                    .background(following ? Color.surAccent : Color.primary.opacity(0.1), in: Capsule())
                                    .foregroundStyle(following ? .white : .primary)
                            }
                            .buttonStyle(SurPressScaleButtonStyle())

                            if !topSongs.isEmpty {
                                Button {
                                    Haptics.light()
                                    player.play(track: topSongs[0], in: topSongs)
                                } label: {
                                    Label("Play", systemImage: "play.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 20)
                                        .padding(.vertical, 10)
                                        .background(Color.surAccent, in: Capsule())
                                        .foregroundStyle(.white)
                                }
                                .buttonStyle(SurPressScaleButtonStyle())

                                Button {
                                    Haptics.light()
                                    player.playAll(tracks: topSongs, shuffled: true)
                                } label: {
                                    Image(systemName: "shuffle")
                                        .font(.subheadline.weight(.semibold))
                                        .padding(11)
                                        .background(Color.primary.opacity(0.1), in: Circle())
                                        .foregroundStyle(.primary)
                                }
                                .buttonStyle(SurPressScaleButtonStyle())
                            }
                        }
                    }
                    .padding(.bottom, 8)
                }

                if isLoading {
                    SurMusicLoaderView(title: "Loading Catalog...", compact: true)
                        .padding(.top, 24)
                } else {
                    if !topSongs.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Top Songs")
                                .font(.title3.weight(.bold))
                                .padding(.horizontal)

                            VStack(spacing: 4) {
                                ForEach(topSongs) { track in
                                    TrackRowView(track: track, library: library, player: player) {
                                        player.play(track: track, in: topSongs)
                                    }
                                }
                            }
                            .padding(.horizontal)
                        }
                    }

                    if !relatedArtists.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Similar Artists")
                                .font(.title3.weight(.bold))
                                .padding(.horizontal)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(relatedArtists) { rel in
                                        NavigationLink {
                                            ArtistDetailView(artist: rel, library: library, player: player)
                                        } label: {
                                            VStack(spacing: 8) {
                                                ArtworkView(artworkURL: rel.artworkURL, cornerRadius: 44, symbolName: "person.fill")
                                                    .frame(width: 88, height: 88)
                                                Text(rel.name)
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                            }
                                            .frame(width: 88)
                                        }
                                        .buttonStyle(SurPressScaleButtonStyle())
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                }
            }
            .padding(.bottom, player.currentTrack != nil ? 130 : 32)
        }
        .trackChromeScroll(coordinateSpaceName: "artistScroll")
        .ignoresSafeArea(edges: .top)
        .background(Color.surSurfaceBackground)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            isLoading = true
            let page = await LastWaveOnlineService.shared.fetchArtistPage(artist: artist)
            topSongs = page.topSongs
            relatedArtists = page.relatedArtists
            isLoading = false
        }
    }
}
