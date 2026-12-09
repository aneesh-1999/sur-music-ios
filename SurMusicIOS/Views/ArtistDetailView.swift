import SwiftUI

struct ArtistDetailView: View {
    let artist: LastWaveOnlineService.OnlineArtist
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var topSongs: [Track] = []
    @State private var albums: [LastWaveOnlineService.OnlineAlbum] = []
    @State private var relatedArtists: [LastWaveOnlineService.OnlineArtist] = []
    @State private var aboutInfo: LastWaveOnlineService.ArtistAboutInfo?
    @State private var artistCanvas: CanvasService.CanvasAsset?
    @State private var isLoading = true
    @State private var showAllTopSongs = false
    @State private var isBioExpanded = false
    @State private var showNavTitle = false

    private var heroArtworkURL: URL? {
        artist.artworkURL ?? topSongs.first?.artworkURL
    }

    private var studioAlbums: [LastWaveOnlineService.OnlineAlbum] {
        albums.filter {
            let sub = $0.subtitle.lowercased()
            return !sub.contains("single") && !sub.contains("ep")
        }
    }

    private var singlesAndEPs: [LastWaveOnlineService.OnlineAlbum] {
        albums.filter {
            let sub = $0.subtitle.lowercased()
            return sub.contains("single") || sub.contains("ep")
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                // Stretchy Apple Music Hero Header
                GeometryReader { geo in
                    let minY = geo.frame(in: .named("artistScroll")).minY
                    let pullDown = max(0, minY)
                    let scrollFade = minY < 0 ? max(0.0, 1.0 + (minY / 240.0)) : 1.0

                    ZStack(alignment: .bottomLeading) {
                        ZStack {
                            ArtworkView(
                                artworkData: topSongs.first?.artworkData,
                                artworkURL: heroArtworkURL,
                                cornerRadius: 0,
                                symbolName: "music.mic"
                            )

                            if AppPreferences.shared.animatedCanvasEnabled,
                               !reduceMotion,
                               let motionURL = artistCanvas?.wideURL ?? artistCanvas?.primaryURL {
                                CanvasMotionView(url: motionURL)
                                    .transition(.opacity)
                            }
                        }
                        .frame(width: geo.size.width, height: 340 + pullDown)
                        .clipped()
                        .opacity(scrollFade)
                        .overlay(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.35),
                                    .init(color: Color.surSurfaceBackground.opacity(0.6), location: 0.78),
                                    .init(color: Color.surSurfaceBackground, location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        HStack(alignment: .center, spacing: 12) {
                            Text(artist.name)
                                .font(.largeTitle.weight(.bold))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
                                .lineLimit(2)

                            Spacer()

                            if !topSongs.isEmpty {
                                Button {
                                    Haptics.light()
                                    player.play(track: topSongs[0], in: topSongs)
                                } label: {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(.white)
                                        .offset(x: 1)
                                        .frame(width: 44, height: 44)
                                        .background(Color.surAccent, in: Circle())
                                        .shadow(color: Color.surAccent.opacity(0.45), radius: 10, y: 4)
                                }
                                .buttonStyle(SurPressScaleButtonStyle())
                                .accessibilityLabel("Play")
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 16)
                    }
                    .offset(y: minY > 0 ? -minY : 0)
                    .onChange(of: minY) { _, y in
                        let shouldShow = y < -210
                        if shouldShow != showNavTitle {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                                showNavTitle = shouldShow
                            }
                        }
                    }
                }
                .frame(height: 340)

                // Play & Shuffle Apple Music Action Buttons
                if !topSongs.isEmpty {
                    HStack(spacing: 12) {
                        Button {
                            Haptics.light()
                            player.play(track: topSongs[0], in: topSongs)
                        } label: {
                            Label("Play", systemImage: "play.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(Color.surAccent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(SurPressScaleButtonStyle())

                        Button {
                            Haptics.light()
                            player.playAll(tracks: topSongs, shuffled: true)
                        } label: {
                            Label("Shuffle", systemImage: "shuffle")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(Color.surAccent.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .foregroundStyle(Color.surAccent)
                        }
                        .buttonStyle(SurPressScaleButtonStyle())
                    }
                    .padding(.horizontal, 20)
                }

                if isLoading {
                    loadingPlaceholders
                } else if topSongs.isEmpty && albums.isEmpty && relatedArtists.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "music.mic")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("No catalog items available for \(artist.name)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                } else {
                    // Top Songs (numbered rows, max 5 with See All)
                    if !topSongs.isEmpty {
                        let displayedSongs = showAllTopSongs ? topSongs : Array(topSongs.prefix(5))
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Top Songs")
                                    .font(.title2.weight(.bold))
                                Spacer()
                                if topSongs.count > 5 {
                                    Button(showAllTopSongs ? "Show Less" : "See All") {
                                        Haptics.selection()
                                        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85)) {
                                            showAllTopSongs.toggle()
                                        }
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.surAccent)
                                }
                            }
                            .padding(.horizontal, 20)

                            VStack(spacing: 6) {
                                ForEach(Array(displayedSongs.enumerated()), id: \.element.id) { index, track in
                                    numberedSongRow(index: index + 1, track: track)
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                    }

                    // Albums Carousel
                    if !studioAlbums.isEmpty {
                        albumCarouselSection(title: "Albums", items: studioAlbums)
                    }

                    // Singles & EPs Carousel
                    if !singlesAndEPs.isEmpty {
                        albumCarouselSection(title: "Singles & EPs", items: singlesAndEPs)
                    }

                    // Similar Artists Carousel
                    if !relatedArtists.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Similar Artists")
                                .font(.title2.weight(.bold))
                                .padding(.horizontal, 20)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 16) {
                                    ForEach(relatedArtists) { rel in
                                        NavigationLink {
                                            ArtistDetailView(artist: rel, library: library, player: player)
                                        } label: {
                                            VStack(spacing: 8) {
                                                ArtworkView(artworkURL: rel.artworkURL, cornerRadius: 48, symbolName: "person.fill")
                                                    .frame(width: 96, height: 96)
                                                Text(rel.name)
                                                    .font(.subheadline.weight(.medium))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                            }
                                            .frame(width: 96)
                                        }
                                        .buttonStyle(SurPressScaleButtonStyle())
                                    }
                                }
                                .padding(.horizontal, 20)
                            }
                        }
                    }

                    // About Artist Card (shown only when reliable bio or facts exist)
                    if let about = aboutInfo, hasDisplayableAbout(about) {
                        aboutSection(about: about)
                    }
                }
            }
            .padding(.bottom, player.currentTrack != nil ? 130 : 36)
        }
        .coordinateSpace(name: "artistScroll")
        .trackChromeScroll(coordinateSpaceName: "artistScroll")
        .ignoresSafeArea(edges: .top)
        .background(Color.surSurfaceBackground)
        .navigationTitle(showNavTitle ? artist.name : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    Haptics.medium()
                    library.toggleFollowArtist(artist)
                } label: {
                    let following = library.isFollowingArtist(artist)
                    Image(systemName: following ? "star.fill" : "star")
                        .foregroundStyle(following ? Color.surAccent : .primary)
                }

                Menu {
                    let following = library.isFollowingArtist(artist)
                    Button {
                        Haptics.medium()
                        library.toggleFollowArtist(artist)
                    } label: {
                        Label(following ? "Unfollow Artist" : "Follow Artist", systemImage: following ? "star.slash" : "star")
                    }

                    if let first = topSongs.first {
                        Button {
                            Haptics.light()
                            player.playNextInQueue(first)
                        } label: {
                            Label("Play Next", systemImage: "text.insert")
                        }

                        Button {
                            Haptics.light()
                            for track in topSongs {
                                player.appendToQueue(track)
                            }
                        } label: {
                            Label("Add to Queue", systemImage: "text.append")
                        }
                    }

                    ShareLink(item: artist.name) {
                        Label("Share Artist", systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task(id: artist.id) {
            isLoading = true
            isBioExpanded = false
            aboutInfo = nil
            artistCanvas = nil
            async let pageTask = LastWaveOnlineService.shared.fetchArtistPage(artist: artist)
            async let canvasTask = CanvasService.shared.fetchArtistCanvas(artist: artist.name)
            let page = await pageTask
            topSongs = page.topSongs
            albums = page.albums
            relatedArtists = page.relatedArtists
            aboutInfo = page.about
            isLoading = false

            // Non-blocking background bio & facts enrichment
            let aboutTask = Task {
                await ArtistBioService.shared.fetchAbout(
                    artist: artist,
                    existingAbout: page.about,
                    topSongs: page.topSongs,
                    albums: page.albums
                )
            }
            if AppPreferences.shared.animatedCanvasEnabled, !reduceMotion {
                artistCanvas = await canvasTask
            }
            if let enriched = await aboutTask.value, !Task.isCancelled {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                    aboutInfo = enriched
                }
            }
        }
    }

    @ViewBuilder
    private func numberedSongRow(index: Int, track: Track) -> some View {
        HStack(spacing: 12) {
            Button {
                Haptics.light()
                player.play(track: track, in: topSongs)
            } label: {
                HStack(spacing: 12) {
                    Text("\(index)")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, alignment: .center)

                    ArtworkView(track: track, cornerRadius: 8)
                        .frame(width: 48, height: 48)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        let sub = (track.album.isEmpty || track.album == "Unknown Album") ? track.artist : track.album
                        Text(sub)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    Haptics.light()
                    player.playNextInQueue(track)
                } label: {
                    Label("Play Next", systemImage: "text.insert")
                }
                Button {
                    Haptics.light()
                    player.appendToQueue(track)
                } label: {
                    Label("Add to Queue", systemImage: "text.append")
                }
                if track.isOnline {
                    Button {
                        Haptics.light()
                        _ = library.addOnlineTrack(track)
                    } label: {
                        Label("Add to Library", systemImage: "plus")
                    }
                }
                ShareLink(item: track.videoId.map { "https://music.youtube.com/watch?v=\($0)" } ?? "\(track.title) — \(track.artist)") {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func albumCarouselSection(title: String, items: [LastWaveOnlineService.OnlineAlbum]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.weight(.bold))
                .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(items) { album in
                        NavigationLink {
                            AlbumDetailView(album: album, library: library, player: player)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ArtworkView(artworkURL: album.artworkURL, cornerRadius: 10, symbolName: "square.stack")
                                    .frame(width: 152, height: 152)
                                Text(album.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if !album.subtitle.isEmpty {
                                    Text(album.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: 152, alignment: .leading)
                        }
                        .buttonStyle(SurPressScaleButtonStyle())
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private func hasDisplayableAbout(_ about: LastWaveOnlineService.ArtistAboutInfo) -> Bool {
        if let bio = about.bio, !bio.isEmpty { return true }
        if about.origin != nil || about.subscriberCount != nil || about.activeYears != nil || !about.genres.isEmpty {
            return true
        }
        return false
    }

    @ViewBuilder
    private func aboutSection(about: LastWaveOnlineService.ArtistAboutInfo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("About \(artist.name)")
                .font(.title2.weight(.bold))
                .padding(.horizontal, 20)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    ArtworkView(
                        artworkData: topSongs.first?.artworkData,
                        artworkURL: about.imageURL ?? heroArtworkURL,
                        cornerRadius: 28,
                        symbolName: "person.fill"
                    )
                    .frame(width: 56, height: 56)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(artist.name)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        let subtitleParts = [about.artistType, about.origin, about.activeYears]
                            .compactMap { $0 }
                            .filter { !$0.isEmpty }
                        if !subtitleParts.isEmpty {
                            Text(subtitleParts.joined(separator: " · "))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer()
                }

                if let bio = about.bio, !bio.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(bio)
                            .font(.subheadline)
                            .foregroundStyle(.primary.opacity(0.9))
                            .lineSpacing(3)
                            .lineLimit(isBioExpanded ? nil : 4)

                        Button(isBioExpanded ? "Less" : "More") {
                            Haptics.selection()
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                isBioExpanded.toggle()
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.surAccent)
                    }
                }

                // Small facts grid (origin, genres, subscribers, active years)
                let facts: [(String, String)] = {
                    var items: [(String, String)] = []
                    if let origin = about.origin, !origin.isEmpty {
                        items.append(("ORIGIN", origin))
                    }
                    if !about.genres.isEmpty {
                        items.append(("GENRE", about.genres.prefix(2).joined(separator: ", ")))
                    }
                    if let subs = about.subscriberCount, !subs.isEmpty {
                        items.append(("SUBSCRIBERS", subs))
                    }
                    if let years = about.activeYears, !years.isEmpty {
                        items.append(("ACTIVE", years))
                    }
                    return items
                }()

                if !facts.isEmpty {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
                        ForEach(facts, id: \.0) { label, value in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(label)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.secondary)
                                Text(value)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.top, 2)
                }

                // Attribution link (required by Wikipedia CC BY-SA 4.0)
                if let sourceName = about.sourceName {
                    if let sourceURL = about.sourceURL {
                        Link(destination: sourceURL) {
                            HStack(spacing: 4) {
                                Text("Source: \(sourceName) (CC BY-SA 4.0)")
                                Image(systemName: "arrow.up.right")
                            }
                            .font(.caption)
                            .foregroundStyle(Color.surAccent)
                        }
                    } else {
                        Text("Source: \(sourceName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(16)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 20)
        }
    }

    private var loadingPlaceholders: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(0..<5, id: \.self) { _ in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.primary.opacity(0.08))
                            .frame(width: 180, height: 14)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.primary.opacity(0.05))
                            .frame(width: 120, height: 12)
                    }
                    Spacer()
                }
            }
        }
        .padding(.horizontal, 20)
        .redacted(reason: .placeholder)
    }
}
