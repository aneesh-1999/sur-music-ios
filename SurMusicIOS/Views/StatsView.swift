import SwiftUI

/// Last.fm / Apple Music Replay-inspired Listening Statistics dashboard for iPhone.
struct StatsView: View {
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine

    enum StatsScope: String, CaseIterable, Identifiable {
        case allTime = "All Time"
        case recent = "Recent"
        case favorites = "Favorites"
        var id: String { rawValue }
    }

    @State private var scope: StatsScope = .allTime

    private var sourceTracks: [Track] {
        switch scope {
        case .allTime:
            var seen = Set<String>()
            var combined: [Track] = []
            for track in library.tracks + library.recentlyPlayed {
                let key = track.videoId ?? track.url.absoluteString
                if seen.insert(key).inserted {
                    combined.append(track)
                }
            }
            return combined
        case .recent:
            return library.recentlyPlayed
        case .favorites:
            return library.favoriteTracks
        }
    }

    private var totalPlays: Int {
        let countSum = sourceTracks.reduce(0) { $0 + max($1.playCount, scope == .recent ? 1 : 0) }
        return max(countSum, scope == .recent ? library.recentlyPlayed.count : 0)
    }

    private var totalListeningSeconds: TimeInterval {
        sourceTracks.reduce(0) { acc, track in
            let plays = max(track.playCount, scope == .recent ? 1 : 0)
            let dur = track.duration > 0 ? track.duration : 210
            return acc + (Double(plays) * dur)
        }
    }

    private var formattedListeningTime: String {
        let totalMinutes = Int((totalListeningSeconds / 60).rounded())
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours > 0 {
            return "\(hours)h \(mins)m"
        }
        return "\(mins)m"
    }

    private struct RankedArtist: Identifiable {
        let id: String
        let artistId: String?
        let name: String
        let plays: Int
        let artworkURL: URL?
        let artworkData: Data?
    }

    private var topArtists: [RankedArtist] {
        var counts: [String: (artistId: String?, name: String, plays: Int, artworkURL: URL?, artworkData: Data?)] = [:]
        for track in sourceTracks {
            let name = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name != "Unknown Artist", name != "Sur Music" else { continue }
            let plays = max(track.playCount, 1)
            let key = track.artistId ?? name.lowercased()
            if var existing = counts[key] {
                existing.plays += plays
                if existing.artistId == nil { existing.artistId = track.artistId }
                if existing.artworkURL == nil { existing.artworkURL = track.artworkURL }
                if existing.artworkData == nil { existing.artworkData = track.artworkData }
                counts[key] = existing
            } else {
                counts[key] = (track.artistId, name, plays, track.artworkURL, track.artworkData)
            }
        }
        return counts.map { key, val in
            RankedArtist(id: key, artistId: val.artistId, name: val.name, plays: val.plays, artworkURL: val.artworkURL, artworkData: val.artworkData)
        }
        .sorted { $0.plays > $1.plays }
    }

    private var topTracks: [Track] {
        sourceTracks
            .filter { $0.playCount > 0 || scope == .recent || scope == .favorites }
            .sorted {
                if $0.playCount != $1.playCount { return $0.playCount > $1.playCount }
                return ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast)
            }
    }

    private struct RankedAlbum: Identifiable {
        let id: String
        let title: String
        let artist: String
        let plays: Int
        let artworkURL: URL?
        let artworkData: Data?
        let tracks: [Track]
    }

    private var topAlbums: [RankedAlbum] {
        var groups: [String: (title: String, artist: String, plays: Int, artworkURL: URL?, artworkData: Data?, tracks: [Track])] = [:]
        for track in sourceTracks {
            let album = track.album.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !album.isEmpty, album != "Sur Music", album != "Unknown Album" else { continue }
            let key = "\(album.lowercased())::\(track.artist.lowercased())"
            let plays = max(track.playCount, 1)
            if var existing = groups[key] {
                existing.plays += plays
                existing.tracks.append(track)
                groups[key] = existing
            } else {
                groups[key] = (album, track.artist, plays, track.artworkURL, track.artworkData, [track])
            }
        }
        return groups.map { key, val in
            RankedAlbum(
                id: key,
                title: val.title,
                artist: val.artist,
                plays: val.plays,
                artworkURL: val.artworkURL,
                artworkData: val.artworkData,
                tracks: val.tracks
            )
        }
        .sorted { $0.plays > $1.plays }
    }

    var body: some View {
        ZStack(alignment: .top) {
            RadialGradient(
                colors: [Color.surAccent.opacity(0.20), .clear],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 340
            )
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    // Header
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Stats")
                            .font(.largeTitle.weight(.bold))
                        Text("Your listening activity & top replays")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)

                    // Scope Filter Pills
                    HStack(spacing: 8) {
                        ForEach(StatsScope.allCases) { item in
                            let active = scope == item
                            Button {
                                Haptics.selection()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                    scope = item
                                }
                            } label: {
                                Text(item.rawValue)
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(active ? Color.surAccent : Color.primary.opacity(0.08), in: Capsule())
                                    .foregroundStyle(active ? .white : .primary)
                            }
                            .buttonStyle(SurPressScaleButtonStyle())
                        }
                    }
                    .padding(.horizontal, 16)

                    // 2x2 Summary KPI Cards
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        kpiCard(title: "Total Plays", value: "\(totalPlays)", icon: "play.circle.fill", tint: Color.surAccent)
                        kpiCard(title: "Time Listened", value: formattedListeningTime, icon: "clock.fill", tint: .purple)
                        kpiCard(title: "Artists Heard", value: "\(topArtists.count)", icon: "person.2.fill", tint: .blue)
                        kpiCard(title: "Favorites", value: "\(library.favoriteTracks.count)", icon: "heart.fill", tint: .pink)
                    }
                    .padding(.horizontal, 16)

                    if topTracks.isEmpty && topArtists.isEmpty {
                        ContentUnavailableView(
                            "No Listening Stats Yet",
                            systemImage: "chart.bar.xaxis",
                            description: Text("Play a few songs on Sur Music to see your top tracks, artists, and listening time.")
                        )
                        .padding(.top, 36)
                    } else {
                        // #1 Top Artist Spotlight
                        if let leadArtist = topArtists.first {
                            topArtistSpotlight(artist: leadArtist)
                                .padding(.horizontal, 16)
                        }

                        // Top Artists Shelf
                        if !topArtists.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Top Artists")
                                    .font(.title3.weight(.bold))
                                    .padding(.horizontal, 16)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 14) {
                                        ForEach(Array(topArtists.prefix(12).enumerated()), id: \.element.id) { index, artist in
                                            NavigationLink {
                                                ArtistDetailView(
                                                    artist: LastWaveOnlineService.OnlineArtist(
                                                        id: artist.artistId ?? artist.id,
                                                        name: artist.name,
                                                        subtitle: "\(artist.plays) plays",
                                                        artworkURL: artist.artworkURL
                                                    ),
                                                    library: library,
                                                    player: player
                                                )
                                            } label: {
                                                VStack(spacing: 6) {
                                                    ZStack(alignment: .topLeading) {
                                                        ArtworkView(
                                                            artworkData: artist.artworkData,
                                                            artworkURL: artist.artworkURL,
                                                            cornerRadius: 42,
                                                            symbolName: "person.fill"
                                                        )
                                                        .frame(width: 84, height: 84)
                                                        .clipShape(Circle())
                                                        .shadow(color: .black.opacity(0.22), radius: 8, y: 4)

                                                        Text("#\(index + 1)")
                                                            .font(.caption2.weight(.bold))
                                                            .foregroundStyle(.white)
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 2)
                                                            .background(index == 0 ? Color.surAccent : Color.black.opacity(0.7), in: Capsule())
                                                    }

                                                    Text(artist.name)
                                                        .font(.caption.weight(.semibold))
                                                        .foregroundStyle(.primary)
                                                        .lineLimit(1)

                                                    Text("\(artist.plays) plays")
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                }
                                                .frame(width: 90)
                                            }
                                            .buttonStyle(SurPressScaleButtonStyle())
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }
                        }

                        // Most Played Songs
                        if !topTracks.isEmpty {
                            let maxPlays = max(topTracks.first?.playCount ?? 1, 1)
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("Most Played Songs")
                                        .font(.title3.weight(.bold))
                                    Spacer()
                                    Button("Play Top") {
                                        Haptics.light()
                                        player.play(track: topTracks[0], in: topTracks)
                                    }
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .liquidGlassCapsule()
                                }
                                .padding(.horizontal, 16)

                                VStack(spacing: 8) {
                                    ForEach(Array(topTracks.prefix(12).enumerated()), id: \.element.id) { idx, track in
                                        let plays = max(track.playCount, scope == .recent ? 1 : 0)
                                        let ratio = min(1.0, Double(plays) / Double(maxPlays))

                                        Button {
                                            Haptics.light()
                                            player.play(track: track, in: topTracks)
                                        } label: {
                                            HStack(spacing: 12) {
                                                Text("\(idx + 1)")
                                                    .font(.subheadline.weight(.bold))
                                                    .foregroundStyle(idx < 3 ? Color.surAccent : .secondary)
                                                    .frame(width: 24)

                                                ArtworkView(track: track, cornerRadius: 10)
                                                    .frame(width: 48, height: 48)

                                                VStack(alignment: .leading, spacing: 4) {
                                                    Text(track.title)
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(.primary)
                                                        .lineLimit(1)
                                                    Text(track.artist)
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)

                                                    GeometryReader { geo in
                                                        ZStack(alignment: .leading) {
                                                            Capsule().fill(Color.primary.opacity(0.08))
                                                            Capsule()
                                                                .fill(Color.surAccent.opacity(0.75))
                                                                .frame(width: max(8, geo.size.width * ratio))
                                                        }
                                                    }
                                                    .frame(height: 3.5)
                                                }

                                                Text("\(plays)")
                                                    .font(.caption.weight(.bold))
                                                    .foregroundStyle(.secondary)
                                                    .padding(.horizontal, 9)
                                                    .padding(.vertical, 4)
                                                    .background(Color.primary.opacity(0.08), in: Capsule())
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .liquidGlass(cornerRadius: 16)
                                        }
                                        .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.98))
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }

                        // Top Albums
                        if !topAlbums.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Top Albums")
                                    .font(.title3.weight(.bold))
                                    .padding(.horizontal, 16)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(topAlbums.prefix(10)) { album in
                                            Button {
                                                Haptics.light()
                                                if let first = album.tracks.first {
                                                    player.play(track: first, in: album.tracks)
                                                }
                                            } label: {
                                                VStack(alignment: .leading, spacing: 6) {
                                                    ArtworkView(
                                                        artworkData: album.artworkData,
                                                        artworkURL: album.artworkURL,
                                                        cornerRadius: 14,
                                                        symbolName: "square.stack"
                                                    )
                                                    .frame(width: 132, height: 132)
                                                    .shadow(color: .black.opacity(0.18), radius: 8, y: 4)

                                                    Text(album.title)
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(.primary)
                                                        .lineLimit(1)
                                                    Text("\(album.plays) plays")
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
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

                        // Recent Play History
                        if !library.recentlyPlayed.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Recently Played")
                                    .font(.title3.weight(.bold))
                                    .padding(.horizontal, 16)

                                VStack(spacing: 4) {
                                    ForEach(library.recentlyPlayed.prefix(10)) { track in
                                        HStack(spacing: 12) {
                                            ArtworkView(track: track, cornerRadius: 10)
                                                .frame(width: 44, height: 44)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(track.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .lineLimit(1)
                                                Text(track.artist)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            if let date = track.lastPlayedAt {
                                                Text(date, style: .relative)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 5)
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            Haptics.light()
                                            player.play(track: track, in: library.recentlyPlayed)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, player.currentTrack != nil ? 142 : 76)
            }
            .trackChromeScroll(coordinateSpaceName: "statsScroll")
        }
        .background(Color.surSurfaceBackground)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func kpiCard(title: String, value: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
                Spacer()
            }
            Text(value)
                .font(.title2.weight(.bold))
                .foregroundStyle(.primary)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .liquidGlass(cornerRadius: 18)
    }

    private func topArtistSpotlight(artist: RankedArtist) -> some View {
        NavigationLink {
            ArtistDetailView(
                artist: LastWaveOnlineService.OnlineArtist(
                    id: artist.artistId ?? artist.id,
                    name: artist.name,
                    subtitle: "\(artist.plays) plays",
                    artworkURL: artist.artworkURL
                ),
                library: library,
                player: player
            )
        } label: {
            ZStack(alignment: .leading) {
                ArtworkView(
                    artworkData: artist.artworkData,
                    artworkURL: artist.artworkURL,
                    cornerRadius: 20,
                    symbolName: "person.fill"
                )
                .frame(height: 112)
                .frame(maxWidth: .infinity)
                .clipped()
                .blur(radius: 26)
                .scaleEffect(1.2)
                .overlay(Color.black.opacity(0.48))

                HStack(spacing: 14) {
                    ArtworkView(
                        artworkData: artist.artworkData,
                        artworkURL: artist.artworkURL,
                        cornerRadius: 36,
                        symbolName: "person.fill"
                    )
                    .frame(width: 72, height: 72)
                    .clipShape(Circle())
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 4)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("#1 TOP ARTIST")
                            .font(.caption2.weight(.bold))
                            .tracking(1.0)
                            .foregroundStyle(Color.surAccent)
                        Text(artist.name)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("\(artist.plays) plays")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.78))
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .padding(14)
            }
            .frame(height: 112)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.white.opacity(0.2), lineWidth: 0.85)
            )
            .shadow(color: .black.opacity(0.2), radius: 12, y: 5)
        }
        .buttonStyle(SurPressScaleButtonStyle())
    }
}
