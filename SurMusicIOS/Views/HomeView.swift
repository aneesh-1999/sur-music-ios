import SwiftUI

struct HomeView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine
    var scrollCollapse: ScrollCollapseModel? = nil
    @State private var preferences = AppPreferences.shared

    @State private var trendingTracks: [Track] = []
    @State private var quickPicks: [Track] = []
    @State private var chillTracks: [Track] = []
    @State private var popHits: [Track] = []
    @State private var personalizedFeed: LastWaveOnlineService.PersonalizedHomeFeed?
    @State private var moodTracks: [Track] = []
    @State private var selectedMood: String?
    @State private var isLoading = true
    @State private var isLoadingMood = false
    @State private var showProfileSheet = false
    @State private var headerScrollOffset: CGFloat = 0
    @State private var heroPalette: ArtworkPalette = .fallback
    @State private var hasAppeared = false

    private let moods = ["Chill", "Workout", "Focus", "Party", "Romance", "Sleep", "Feel Good"]

    private var greetingTitle: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let base: String
        switch hour {
        case 5..<12: base = "Good Morning"
        case 12..<17: base = "Good Afternoon"
        case 17..<22: base = "Good Evening"
        default: base = "Good Night"
        }
        let name = preferences.userDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? base : "\(base), \(name)"
    }

    var body: some View {
        let isPersonalized = personalizedFeed?.isPersonalized == true
        let activeQuickPicks = (personalizedFeed?.quickPicks.isEmpty == false)
            ? (personalizedFeed?.quickPicks ?? quickPicks)
            : quickPicks
        let spotlightTrack = personalizedFeed?.topPicksForYou.first
            ?? activeQuickPicks.first
            ?? trendingTracks.first

        let collapseFraction = min(1, max(0, -headerScrollOffset / 54.0))

        ZStack(alignment: .top) {
            // Calm, rich ambient backdrop tinted from the current or featured track's ArtworkPalette
            HomeAmbientBackdrop(
                palette: heroPalette,
                colorScheme: colorScheme
            )

            VStack(spacing: 0) {
                // Collapsing Header + Pinned Search Pill (20pt side margins)
                VStack(spacing: 12) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: collapseFraction > 0.6 ? 0 : 2) {
                            Text(greetingTitle)
                                .font(collapseFraction > 0.6 ? .headline.weight(.bold) : .title.weight(.bold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: collapseFraction > 0.6)

                            if collapseFraction <= 0.6 {
                                Text("Your music, shaped by what you love")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .transition(.opacity)
                            }
                        }

                        Spacer(minLength: 8)

                        Button {
                            Haptics.light()
                            showProfileSheet = true
                        } label: {
                            UserAvatarCircleView(
                                avatarData: preferences.userAvatarData,
                                size: collapseFraction > 0.6 ? 34 : 42
                            )
                            .liquidGlassCircle()
                            .contentShape(Circle())
                        }
                        .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.9))
                    }

                    // Single rounded Search pill with mic button
                    NavigationLink {
                        SearchView(library: library, player: player)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text("Search songs, artists, albums, lyrics...")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "mic.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(heroPalette.primary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(
                            colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.98))
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 10)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        NonLazyScrollSensor(coordinateSpaceName: "homeScroll", model: scrollCollapse)
                        GeometryReader { offsetGeo in
                            let y = offsetGeo.frame(in: .named("homeScroll")).minY
                            Color.clear
                                .onChange(of: y) { _, newY in
                                    headerScrollOffset = newY
                                }
                        }
                        .frame(height: 0)

                        LazyVStack(alignment: .leading, spacing: 28) {
                            // 1. Mood Filter Chips
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(moods, id: \.self) { mood in
                                        let active = selectedMood == mood
                                        Button {
                                            Haptics.selection()
                                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) {
                                                if active {
                                                    selectedMood = nil
                                                    moodTracks = []
                                                } else {
                                                    selectedMood = mood
                                                }
                                            }
                                            if !active {
                                                Task {
                                                    isLoadingMood = true
                                                    let fetched = await LastWaveOnlineService.shared.fetchMoodTracks(mood: mood)
                                                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                                                        moodTracks = fetched
                                                        isLoadingMood = false
                                                    }
                                                }
                                            }
                                        } label: {
                                            Text(mood)
                                                .font(.subheadline.weight(.semibold))
                                                .padding(.horizontal, 16)
                                                .padding(.vertical, 8)
                                                .background(
                                                    active ? heroPalette.primary : (colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06)),
                                                    in: Capsule()
                                                )
                                                .foregroundStyle(active ? .white : .primary)
                                        }
                                        .buttonStyle(SurPressScaleButtonStyle())
                                    }
                                }
                                .padding(.horizontal, 20)
                            }

                            // Active Mood Feed (crossfaded)
                            if let mood = selectedMood {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text("\(mood) Mix")
                                        .font(.title2.weight(.bold))
                                        .padding(.horizontal, 20)

                                    if isLoadingMood {
                                        VStack(spacing: 10) {
                                            ForEach(0..<4, id: \.self) { _ in
                                                ShimmerSkeletonRow()
                                            }
                                        }
                                        .padding(.horizontal, 20)
                                    } else {
                                        trackListSection(tracks: Array(moodTracks.prefix(12)))
                                    }
                                }
                                .transition(.opacity)
                            }

                            // 2. Full-Bleed Parallax Hero Card
                            if selectedMood == nil, let spotlight = spotlightTrack {
                                let context = personalizedFeed?.topPicksForYou.isEmpty == false
                                    ? (personalizedFeed?.topPicksForYou ?? activeQuickPicks)
                                    : (activeQuickPicks.isEmpty ? trendingTracks : activeQuickPicks)
                                spotlightHeroCard(
                                    track: spotlight,
                                    context: context,
                                    badge: isPersonalized ? "TOP PICK FOR YOU" : "FEATURED",
                                    whyThis: isPersonalized && !(personalizedFeed?.primarySeedLabel.isEmpty ?? true)
                                        ? "Why this · Because you listen to \(personalizedFeed?.primarySeedLabel ?? "")"
                                        : nil
                                )
                                .padding(.horizontal, 20)
                                .transition(.opacity)
                                .modifier(HomeStaggerModifier(index: 0, appeared: hasAppeared, reduceMotion: reduceMotion))
                            }

                            // 3. Recently Played (at the top when user has history)
                            if selectedMood == nil, !library.recentlyPlayed.isEmpty {
                                artworkShelf(
                                    title: "Recently Played",
                                    subtitle: "Pick up where you left off",
                                    tracks: Array(library.recentlyPlayed.prefix(12)),
                                    size: 138,
                                    showSeeAll: library.recentlyPlayed.count > 4
                                )
                                .modifier(HomeStaggerModifier(index: 1, appeared: hasAppeared, reduceMotion: reduceMotion))
                            }

                            // 4. Artists You Follow
                            if selectedMood == nil, !library.followedArtists.isEmpty {
                                artistShelf(title: "Artists You Follow", subtitle: "Your favorite creators", artists: library.followedArtists)
                            }

                            if selectedMood == nil && isLoading {
                                homeSkeletonSections
                            } else if selectedMood == nil {
                                // 5. Made For You (Large rounded mix cards with palette gradient + artwork stack)
                                if let mixes = personalizedFeed?.mixes, !mixes.isEmpty {
                                    madeForYouShelf(mixes: mixes)
                                }

                                // 6. Quick Picks (2-column compact tile grid)
                                if !activeQuickPicks.isEmpty {
                                    VStack(alignment: .leading, spacing: 12) {
                                        HStack(alignment: .bottom) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text("Quick Picks")
                                                    .font(.title2.weight(.bold))
                                                Text(isPersonalized ? "Personalized from what you listen to" : "Start radio in one tap")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Button("Play All") {
                                                Haptics.light()
                                                player.play(track: activeQuickPicks[0], in: activeQuickPicks)
                                            }
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(heroPalette.primary)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(heroPalette.primary.opacity(0.14), in: Capsule())
                                        }
                                        .padding(.horizontal, 20)

                                        LazyVGrid(
                                            columns: [
                                                GridItem(.flexible(), spacing: 10),
                                                GridItem(.flexible(), spacing: 10)
                                            ],
                                            spacing: 10
                                        ) {
                                            ForEach(Array(activeQuickPicks.prefix(8))) { track in
                                                QuickPickTile(
                                                    track: track,
                                                    player: player,
                                                    accent: heroPalette.primary,
                                                    colorScheme: colorScheme
                                                ) {
                                                    player.play(track: track, in: activeQuickPicks)
                                                }
                                            }
                                        }
                                        .padding(.horizontal, 20)
                                    }
                                }

                                // 7. Top Picks For You
                                if let topPicksForYou = personalizedFeed?.topPicksForYou, !topPicksForYou.isEmpty {
                                    artworkShelf(
                                        title: "Top Picks for You",
                                        subtitle: "Curated around your taste",
                                        tracks: Array(topPicksForYou.prefix(12)),
                                        size: 146
                                    )
                                }

                                // 8. Your Top Artists
                                if let topArtists = personalizedFeed?.topArtists, !topArtists.isEmpty {
                                    artistShelf(title: "Your Top Artists", subtitle: "Artists you listen to most", artists: topArtists)
                                }

                                // 9. Because You Listened To...
                                if let because = personalizedFeed?.becauseYouListened, !because.isEmpty {
                                    let seed = personalizedFeed?.primarySeedLabel ?? ""
                                    artworkShelf(
                                        title: seed.isEmpty ? "Recommended for You" : "Because You Listened to \(seed)",
                                        subtitle: "Similar vibes & tracks",
                                        tracks: Array(because.prefix(12)),
                                        size: 140
                                    )
                                }

                                // 10. More Like Secondary Artist
                                if let moreLike = personalizedFeed?.moreLikeSecondary, !moreLike.isEmpty {
                                    let seed2 = personalizedFeed?.secondarySeedLabel ?? ""
                                    artworkShelf(
                                        title: seed2.isEmpty ? "More Like Your Favorites" : "More Like \(seed2)",
                                        subtitle: nil,
                                        tracks: Array(moreLike.prefix(12)),
                                        size: 138
                                    )
                                }

                                // 11. Global Discovery Shelves
                                if !trendingTracks.isEmpty {
                                    trendingChartShelf(tracks: Array(trendingTracks.prefix(12)))
                                }

                                if !chillTracks.isEmpty {
                                    artworkShelf(
                                        title: "Chill & Unwind",
                                        subtitle: "Low-key tracks for any hour",
                                        tracks: Array(chillTracks.prefix(12)),
                                        size: 152,
                                        showSeeAll: chillTracks.count > 4
                                    )
                                }

                                if !popHits.isEmpty {
                                    artworkShelf(
                                        title: "Pop Hits",
                                        subtitle: "Fresh picks & global favorites",
                                        tracks: Array(popHits.prefix(12)),
                                        size: 152,
                                        showSeeAll: popHits.count > 4
                                    )
                                }
                            }
                        }
                        .padding(.top, 6)
                        .padding(.bottom, player.currentTrack != nil ? 142 : 76)
                    }
                }
                .trackChromeScroll(coordinateSpaceName: "homeScroll", model: scrollCollapse)
                .refreshable {
                    await loadHome()
                }
            }
        }
        .background(Color.surSurfaceBackground)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: (player.currentTrack ?? spotlightTrack)?.videoId ?? (player.currentTrack ?? spotlightTrack)?.id.uuidString ?? "none") {
            if let paletteTrack = player.currentTrack ?? spotlightTrack {
                let extracted = await ArtworkPaletteExtractor.shared.palette(for: paletteTrack)
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) {
                    heroPalette = extracted
                }
            }
        }
        .task {
            if trendingTracks.isEmpty && quickPicks.isEmpty {
                await loadHome()
            } else if !hasAppeared {
                hasAppeared = true
            }
        }
        .sheet(isPresented: $showProfileSheet) {
            NavigationStack {
                SettingsView(library: library, player: player, isSheet: true)
            }
        }
    }

    private func spotlightHeroCard(track: Track, context: [Track], badge: String, whyThis: String?) -> some View {
        Button {
            Haptics.light()
            player.play(track: track, in: context)
        } label: {
            GeometryReader { geo in
                let minY = geo.frame(in: .named("homeScroll")).minY
                let parallax = reduceMotion ? 0 : max(-18, min(18, (minY - 140) * 0.08))

                ZStack(alignment: .bottomLeading) {
                    ArtworkView(track: track, cornerRadius: 0)
                        .frame(width: geo.size.width, height: 320)
                        .offset(y: parallax)
                        .clipped()
                        .overlay(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.15),
                                    .init(color: heroPalette.primary.opacity(0.32), location: 0.52),
                                    .init(color: .black.opacity(0.86), location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Text(badge)
                                .font(.caption2.weight(.bold))
                                .tracking(1.1)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(.ultraThinMaterial, in: Capsule())

                            Spacer()
                        }

                        Spacer()

                        if let whyThis {
                            Text(whyThis)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.84))
                                .lineLimit(2)
                        }

                        HStack(alignment: .bottom, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(track.title)
                                    .font(.title2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                Text(track.artist)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.82))
                                    .lineLimit(2)
                            }

                            Spacer(minLength: 8)

                            Label("Play", systemImage: "play.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(.white, in: Capsule())
                        }
                    }
                    .padding(18)
                }
                .frame(width: geo.size.width, height: 296)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(.white.opacity(0.16), lineWidth: 0.75)
                )
                .shadow(color: heroPalette.primary.opacity(0.22), radius: 18, y: 8)
            }
            .frame(height: 296)
        }
        .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.98))
    }

    private func madeForYouShelf(mixes: [LastWaveOnlineService.PersonalizedMix]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Made for You")
                    .font(.title2.weight(.bold))
                Text("Personalized mixes updated from your listening")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(mixes) { mix in
                        Button {
                            Haptics.light()
                            if let first = mix.tracks.first {
                                player.play(track: first, in: mix.tracks)
                            }
                        } label: {
                            ZStack(alignment: .bottomLeading) {
                                LinearGradient(
                                    colors: [
                                        heroPalette.primary.opacity(0.85),
                                        heroPalette.secondary.opacity(0.62),
                                        Color.black.opacity(0.9)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )

                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(alignment: .top) {
                                        Text(mix.tag.uppercased())
                                            .font(.caption2.weight(.bold))
                                            .tracking(0.8)
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(.white.opacity(0.18), in: Capsule())

                                        Spacer()

                                        // Small fanned stack of artwork from the mix
                                        let stackTracks = Array(mix.tracks.prefix(3))
                                        ZStack(alignment: .trailing) {
                                            ForEach(Array(stackTracks.enumerated().reversed()), id: \.offset) { idx, t in
                                                ArtworkView(track: t, cornerRadius: 8)
                                                    .frame(width: 56, height: 56)
                                                    .offset(x: -CGFloat(idx) * 14, y: CGFloat(idx) * 3)
                                                    .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                                            }
                                        }
                                        .frame(width: 92, height: 64, alignment: .trailing)
                                    }

                                    Spacer()

                                    Text(mix.title)
                                        .font(.title3.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(2)

                                    Text(mix.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.8))
                                        .lineLimit(2)
                                }
                                .padding(16)
                            }
                            .frame(width: 236, height: 210)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(.white.opacity(0.16), lineWidth: 0.75)
                            )
                            .shadow(color: .black.opacity(0.18), radius: 10, y: 5)
                        }
                        .buttonStyle(SurPressScaleButtonStyle())
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 20)
            }
            .scrollTargetBehavior(.viewAligned)
        }
    }

    private func trendingChartShelf(tracks: [Track]) -> some View {
        let columns: [[(rank: Int, track: Track)]] = stride(from: 0, to: tracks.count, by: 3).map { start in
            let end = min(start + 3, tracks.count)
            return (start..<end).map { idx in (idx + 1, tracks[idx]) }
        }

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Trending")
                        .font(.title2.weight(.bold))
                    Text("Top charts & viral hits")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                NavigationLink {
                    HomeShelfDetailView(title: "Trending", tracks: tracks, library: library, player: player)
                } label: {
                    Text("See All")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(heroPalette.primary)
                }
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                        VStack(spacing: 8) {
                            ForEach(column, id: \.track.id) { item in
                                Button {
                                    Haptics.light()
                                    player.play(track: item.track, in: tracks)
                                } label: {
                                    HStack(spacing: 12) {
                                        Text("\(item.rank)")
                                            .font(.title3.monospacedDigit().weight(.bold))
                                            .foregroundStyle(item.rank <= 3 ? heroPalette.primary : .secondary)
                                            .frame(width: 24, alignment: .leading)

                                        ArtworkView(track: item.track, cornerRadius: 8)
                                            .frame(width: 48, height: 48)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.track.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Text(item.track.artist)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }

                                        Spacer(minLength: 0)
                                    }
                                    .frame(width: 288, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.98))
                            }
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 20)
            }
            .scrollTargetBehavior(.viewAligned)
        }
    }

    private func artistShelf(title: String, subtitle: String?, artists: [LastWaveOnlineService.OnlineArtist]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title2.weight(.bold))
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(artists) { artist in
                        NavigationLink {
                            ArtistDetailView(artist: artist, library: library, player: player)
                        } label: {
                            VStack(spacing: 8) {
                                ArtworkView(artworkURL: artist.artworkURL, cornerRadius: 46, symbolName: "person.fill")
                                    .frame(width: 92, height: 92)
                                    .clipShape(Circle())
                                    .shadow(color: .black.opacity(0.16), radius: 8, y: 4)

                                Text(artist.name)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(width: 96)
                        }
                        .buttonStyle(SurPressScaleButtonStyle())
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 20)
            }
            .scrollTargetBehavior(.viewAligned)
        }
    }

    private func artworkShelf(title: String, subtitle: String?, tracks: [Track], size: CGFloat, showSeeAll: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.title2.weight(.bold))
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if showSeeAll {
                    NavigationLink {
                        HomeShelfDetailView(title: title, tracks: tracks, library: library, player: player)
                    } label: {
                        Text("See All")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(heroPalette.primary)
                    }
                }
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(tracks) { track in
                        Button {
                            Haptics.light()
                            player.play(track: track, in: tracks)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ArtworkView(track: track, cornerRadius: 14)
                                    .frame(width: size, height: size)
                                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                                Text(track.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(track.artist)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            .frame(width: size, alignment: .leading)
                        }
                        .buttonStyle(SurPressScaleButtonStyle())
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 20)
            }
            .scrollTargetBehavior(.viewAligned)
        }
    }

    private func trackListSection(tracks: [Track]) -> some View {
        VStack(spacing: 4) {
            ForEach(tracks) { track in
                TrackRowView(track: track, library: library, player: player) {
                    player.play(track: track, in: tracks)
                }
            }
        }
        .padding(.horizontal, 20)
    }

    private var homeSkeletonSections: some View {
        VStack(alignment: .leading, spacing: 26) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.primary.opacity(0.08))
                .frame(height: 296)
                .padding(.horizontal, 20)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10)
                ],
                spacing: 10
            ) {
                ForEach(0..<4, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .frame(height: 60)
                }
            }
            .padding(.horizontal, 20)

            HStack(spacing: 14) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 140, height: 140)
                }
            }
            .padding(.horizontal, 20)
        }
        .redacted(reason: .placeholder)
    }

    private func loadHome() async {
        isLoading = true
        async let homeSectionsTask = LastWaveOnlineService.shared.fetchHomeSections()
        async let personalizedTask = LastWaveOnlineService.shared.fetchPersonalizedHomeFeed(
            recentTracks: library.recentlyPlayed,
            favoriteTracks: library.favoriteTracks,
            recentSearches: library.recentSearches,
            followedArtists: library.followedArtists
        )

        do {
            let sections = try await homeSectionsTask
            quickPicks = sections.topPicks
            trendingTracks = sections.trending
            chillTracks = sections.chill
            popHits = sections.popHits
        } catch {
            if let charts = try? await LastWaveOnlineService.shared.fetchBrowseTracks(browseId: "FEmusic_charts") {
                trendingTracks = charts
            }
        }

        personalizedFeed = await personalizedTask
        isLoading = false
        if !hasAppeared {
            if reduceMotion {
                hasAppeared = true
            } else {
                withAnimation(.easeOut(duration: 0.38)) {
                    hasAppeared = true
                }
            }
        }
    }
}

/// Hierarchy-first LastWave-style track row sized cleanly for iPhone.
struct TrackRowView: View {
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
            HStack(spacing: 12) {
                ArtworkView(track: track, cornerRadius: 10)
                    .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isCurrent ? Color.surAccent : .primary)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Menu {
                    Button {
                        player.playNextInQueue(track)
                    } label: {
                        Label("Play Next", systemImage: "text.insert")
                    }
                    Button {
                        let stored = track.isOnline ? library.addOnlineTrack(track) : track
                        library.toggleFavorite(trackID: stored.id)
                    } label: {
                        Label("Favorite", systemImage: "heart")
                    }
                    if track.isOnline {
                        Button {
                            Task { await library.downloadTrack(track) }
                        } label: {
                            Label("Download Offline", systemImage: "arrow.down.circle")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                }
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.98))
    }
}

private struct HomeAmbientBackdrop: View {
    let palette: ArtworkPalette
    let colorScheme: ColorScheme

    var body: some View {
        ZStack {
            Color.surSurfaceBackground

            RadialGradient(
                colors: [
                    palette.primary.opacity(colorScheme == .dark ? 0.24 : 0.14),
                    palette.secondary.opacity(colorScheme == .dark ? 0.10 : 0.05),
                    .clear
                ],
                center: .topLeading,
                startRadius: 20,
                endRadius: 480
            )

            RadialGradient(
                colors: [
                    palette.tertiary.opacity(colorScheme == .dark ? 0.12 : 0.06),
                    .clear
                ],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 360
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

private struct QuickPickTile: View {
    let track: Track
    @Bindable var player: AudioPlayerEngine
    let accent: Color
    let colorScheme: ColorScheme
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
            HStack(spacing: 10) {
                ArtworkView(track: track, cornerRadius: 8)
                    .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isCurrent ? accent : .primary)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                if isCurrent {
                    PlayingBarsIndicator(isPlaying: player.isPlaying, color: accent)
                }
            }
            .padding(6)
            .background(
                (isCurrent
                    ? accent.opacity(colorScheme == .dark ? 0.18 : 0.12)
                    : (colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.045))),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.97))
    }
}

private struct PlayingBarsIndicator: View {
    let isPlaying: Bool
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { idx in
                let h: CGFloat = (isPlaying && !reduceMotion)
                    ? (phase ? [12, 6, 10][idx] : [5, 13, 7][idx])
                    : [8, 11, 6][idx]
                Capsule()
                    .fill(color)
                    .frame(width: 2.5, height: h)
            }
        }
        .frame(width: 14, height: 14, alignment: .bottom)
        .onAppear {
            if isPlaying && !reduceMotion {
                withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) {
                    phase.toggle()
                }
            }
        }
        .onChange(of: isPlaying) { _, playing in
            if playing && !reduceMotion {
                withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) {
                    phase.toggle()
                }
            }
        }
    }
}

private struct HomeShelfDetailView: View {
    let title: String
    let tracks: [Track]
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(tracks) { track in
                    TrackRowView(track: track, library: library, player: player) {
                        player.play(track: track, in: tracks)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, player.currentTrack != nil ? 130 : 32)
        }
        .background(Color.surSurfaceBackground)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
    }
}

private struct HomeStaggerModifier: ViewModifier {
    let index: Int
    let appeared: Bool
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: (appeared || reduceMotion) ? 0 : 12)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.36).delay(Double(index) * 0.04),
                value: appeared
            )
    }
}
