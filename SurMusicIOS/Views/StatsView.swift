import SwiftUI
import Charts

/// Personal Wrapped-style Listening Statistics dashboard for iPhone.
struct StatsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine

    enum StatsPeriod: String, CaseIterable, Identifiable {
        case week = "Week"
        case month = "Month"
        case allTime = "All Time"
        var id: String { rawValue }
    }

    @State private var period: StatsPeriod = .allTime
    @State private var palette: ArtworkPalette = .fallback
    @State private var chartProgress: Double = 0

    private var allKnownTracks: [Track] {
        var seen = Set<String>()
        var combined: [Track] = []
        for track in library.tracks + library.recentlyPlayed {
            let key = track.videoId ?? track.url.absoluteString
            if seen.insert(key).inserted {
                combined.append(track)
            }
        }
        return combined
    }

    private var sourceTracks: [Track] {
        let now = Date()
        let cutoff: Date? = {
            switch period {
            case .week: return Calendar.current.date(byAdding: .day, value: -7, to: now)
            case .month: return Calendar.current.date(byAdding: .day, value: -30, to: now)
            case .allTime: return nil
            }
        }()
        guard let cutoff else { return allKnownTracks }
        return allKnownTracks.filter { track in
            if let played = track.lastPlayedAt {
                return played >= cutoff
            }
            return false
        }
    }

    private var totalPlays: Int {
        sourceTracks.reduce(0) { $0 + max($1.playCount, $1.lastPlayedAt != nil ? 1 : 0) }
    }

    private var totalListeningMinutes: Int {
        let secs = sourceTracks.reduce(0.0) { acc, track in
            let plays = max(track.playCount, track.lastPlayedAt != nil ? 1 : 0)
            let dur = track.duration > 0 ? track.duration : 210
            return acc + (Double(plays) * dur)
        }
        return Int((secs / 60).rounded())
    }

    private var hourlyBuckets: [(hour: Int, label: String, plays: Int)] {
        var counts = Array(repeating: 0, count: 24)
        var hasDates = false
        for track in sourceTracks {
            guard let date = track.lastPlayedAt else { continue }
            hasDates = true
            let hour = Calendar.current.component(.hour, from: date)
            counts[hour] += max(1, track.playCount)
        }
        guard hasDates else { return [] }
        // Group into 4-hour blocks for clean readability
        let labels = ["12a", "4a", "8a", "12p", "4p", "8p"]
        return (0..<6).map { block in
            let start = block * 4
            let sum = counts[start..<(start + 4)].reduce(0, +)
            return (start, labels[block], sum)
        }
    }

    private var genreBreakdown: [(genre: String, plays: Int)] {
        var counts: [String: Int] = [:]
        for track in sourceTracks {
            let g = track.genre.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !g.isEmpty else { continue }
            counts[g, default: 0] += max(1, track.playCount)
        }
        return counts.map { ($0.key, $0.value) }.sorted { $0.1 > $1.1 }.prefix(5).map { $0 }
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
            .filter { $0.playCount > 0 || $0.lastPlayedAt != nil }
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

    private var shareSummaryText: String {
        var lines = ["My Sur Music \(period.rawValue) Replay:"]
        lines.append("• \(totalListeningMinutes) minutes listened (\(totalPlays) plays)")
        if let artist = topArtists.first {
            lines.append("• Top Artist: \(artist.name)")
        }
        if let song = topTracks.first {
            lines.append("• Top Song: \(song.title) — \(song.artist)")
        }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        ZStack(alignment: .top) {
            SurAmbientPaletteBackground(palette: palette)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: SurTokens.Spacing.lg) {
                    // Header + Share
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Stats")
                                .font(SurTokens.TypeScale.pageTitle)
                            Text("Your personal listening recap")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if totalPlays > 0 {
                            ShareLink(item: shareSummaryText) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .frame(width: 40, height: 40)
                                    .background(SurTokens.Colors.surfaceElevated(colorScheme), in: Circle())
                            }
                            .accessibilityLabel("Share Stats Summary")
                        }
                    }
                    .padding(.horizontal, SurTokens.Spacing.page)
                    .padding(.top, 6)

                    // Period Selector Pills
                    HStack(spacing: SurTokens.Spacing.xs) {
                        ForEach(StatsPeriod.allCases) { item in
                            SurPillChip(
                                title: item.rawValue,
                                isSelected: period == item,
                                activeColor: palette.primary
                            ) {
                                withAnimation(reduceMotion ? nil : SurTokens.Motion.transition) {
                                    period = item
                                    chartProgress = 0
                                }
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.65)) {
                                    chartProgress = 1
                                }
                            }
                        }
                    }
                    .padding(.horizontal, SurTokens.Spacing.page)

                    if topTracks.isEmpty && topArtists.isEmpty {
                        SurSurfaceCard {
                            SurEmptyState(
                                icon: "chart.bar.xaxis",
                                title: "Not Enough Data for \(period.rawValue)",
                                message: "Play a few songs on Sur Music to build your listening charts, top artists, and time recap."
                            )
                        }
                        .padding(.horizontal, SurTokens.Spacing.page)
                    } else {
                        // Wrapped Summary Hero Card
                        wrappedSummaryCard
                            .padding(.horizontal, SurTokens.Spacing.page)

                        // Listening by Time of Day (Swift Charts)
                        if !hourlyBuckets.isEmpty {
                            VStack(alignment: .leading, spacing: SurTokens.Spacing.sm) {
                                SurSectionHeader(
                                    title: "Listening Rhythm",
                                    subtitle: "Plays by time of day",
                                    accent: palette.primary
                                )
                                .padding(.horizontal, SurTokens.Spacing.page)

                                SurSurfaceCard(tint: palette.primary) {
                                    Chart(hourlyBuckets, id: \.hour) { bucket in
                                        BarMark(
                                            x: .value("Time", bucket.label),
                                            y: .value("Plays", Double(bucket.plays) * chartProgress)
                                        )
                                        .foregroundStyle(
                                            LinearGradient(
                                                colors: [palette.primary, palette.secondary],
                                                startPoint: .bottom,
                                                endPoint: .top
                                            )
                                        )
                                        .cornerRadius(6)
                                    }
                                    .frame(height: 160)
                                    .padding(SurTokens.Spacing.md)
                                }
                                .padding(.horizontal, SurTokens.Spacing.page)
                            }
                        }

                        // Genre Breakdown (only if genre tags exist)
                        if !genreBreakdown.isEmpty {
                            VStack(alignment: .leading, spacing: SurTokens.Spacing.sm) {
                                SurSectionHeader(title: "Top Genres", accent: palette.primary)
                                    .padding(.horizontal, SurTokens.Spacing.page)

                                SurSurfaceCard {
                                    Chart(genreBreakdown, id: \.genre) { item in
                                        BarMark(
                                            x: .value("Plays", Double(item.plays) * chartProgress),
                                            y: .value("Genre", item.genre)
                                        )
                                        .foregroundStyle(palette.primary)
                                        .cornerRadius(5)
                                    }
                                    .frame(height: CGFloat(genreBreakdown.count * 34 + 16))
                                    .padding(SurTokens.Spacing.md)
                                }
                                .padding(.horizontal, SurTokens.Spacing.page)
                            }
                        }

                        // Top Artists Carousel
                        if !topArtists.isEmpty {
                            VStack(alignment: .leading, spacing: SurTokens.Spacing.sm) {
                                SurSectionHeader(title: "Top Artists", accent: palette.primary)
                                    .padding(.horizontal, SurTokens.Spacing.page)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 14) {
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
                                    .padding(.horizontal, SurTokens.Spacing.page)
                                }
                            }
                        }

                        // Most Played Songs
                        if !topTracks.isEmpty {
                            let maxPlays = max(topTracks.first?.playCount ?? 1, 1)
                            VStack(alignment: .leading, spacing: SurTokens.Spacing.sm) {
                                SurSectionHeader(title: "Top Songs", accent: palette.primary, seeAllTitle: "Play Top") {
                                    player.play(track: topTracks[0], in: topTracks)
                                }
                                .padding(.horizontal, SurTokens.Spacing.page)

                                LazyVStack(spacing: 8) {
                                    ForEach(Array(topTracks.prefix(12).enumerated()), id: \.element.id) { idx, track in
                                        let plays = max(track.playCount, track.lastPlayedAt != nil ? 1 : 0)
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
        .background(SurTokens.Colors.surfaceBase)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: topTracks.first?.id) {
            if let top = topTracks.first {
                palette = await ArtworkPaletteExtractor.shared.palette(for: top)
            }
            if reduceMotion {
                chartProgress = 1
            } else {
                withAnimation(.easeOut(duration: 0.7)) {
                    chartProgress = 1
                }
            }
        }
    }

    private var wrappedSummaryCard: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [palette.primary.opacity(0.92), palette.secondary.opacity(0.70), Color.black.opacity(0.88)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(alignment: .leading, spacing: SurTokens.Spacing.sm) {
                Text("\(period.rawValue.uppercased()) RECAP")
                    .font(SurTokens.TypeScale.badge)
                    .tracking(1.1)
                    .foregroundStyle(.white.opacity(0.85))

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(totalListeningMinutes)")
                        .font(.system(size: 46, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                    Text("min listened · \(totalPlays) plays")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.82))
                }

                Divider().overlay(Color.white.opacity(0.2))

                HStack(spacing: SurTokens.Spacing.md) {
                    if let artist = topArtists.first {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TOP ARTIST")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white.opacity(0.7))
                            Text(artist.name)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                    }

                    if let song = topTracks.first {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TOP SONG")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white.opacity(0.7))
                            Text(song.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .padding(SurTokens.Spacing.page)
        }
        .clipShape(RoundedRectangle(cornerRadius: SurTokens.Radius.hero, style: .continuous))
        .shadow(color: palette.primary.opacity(0.22), radius: 14, y: 6)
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
