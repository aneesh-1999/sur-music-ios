import SwiftUI

enum SurTab: Hashable, CaseIterable {
    case home
    case stats
    case library

    var title: String {
        switch self {
        case .home: return "Home"
        case .stats: return "Stats"
        case .library: return "Library"
        }
    }

    func systemImage(selected: Bool) -> String {
        switch self {
        case .home: return selected ? "house.fill" : "house"
        case .stats: return "chart.bar.xaxis"
        case .library: return "music.note.list"
        }
    }
}

struct RootTabView: View {
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine
    @State private var preferences = AppPreferences.shared

    @State private var selectedTab: SurTab = .home
    @State private var scrollCollapse = ScrollCollapseModel()
    @State private var showNowPlaying = false
    @State private var nowPlayingDragProgress: CGFloat = 0
    @State private var rootHeight: CGFloat = 900
    @State private var pushedArtistFromNowPlaying: LastWaveOnlineService.OnlineArtist?
    @State private var showOnboarding = false

    private var windowSafeAreaInsets: UIEdgeInsets {
        (UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.keyWindow?.safeAreaInsets)
            ?? UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0)
    }
    @State private var isDraggingTab = false
    @State private var tabDragProgress: CGFloat = 0
    @Namespace private var navLensNamespace

    // Apple Music iOS 26/27 Liquid Glass constants:
    private let compactPillSize: CGFloat = 56
    private let navRailWidth: CGFloat = 256
    private let compactStartMargin: CGFloat = 14
    private let compactBottomMargin: CGFloat = 8
    private let compactGap: CGFloat = 8
    private let expandedMiniLift: CGFloat = 72 // 8pt bottom + 56pt nav rail + 8pt gap

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let openProgress: CGFloat = showNowPlaying ? max(0, 1 - nowPlayingDragProgress) : 0

        ZStack {
            Group {
                if #available(iOS 26.1, *) {
                    nativeLiquidGlassRoot
                } else {
                    legacyLiquidGlassRoot
                }
            }
            .overlay {
                if openProgress > 0.001 {
                    Color.black
                        .opacity(0.35 * Double(openProgress))
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.88), value: player.currentTrack != nil)

            if player.currentTrack != nil {
                let insets = windowSafeAreaInsets
                NowPlayingSheet(
                    library: library,
                    player: player,
                    isPresented: showNowPlaying,
                    containerHeight: rootHeight,
                    topSafeArea: max(47, insets.top),
                    bottomSafeArea: max(20, insets.bottom),
                    onDismiss: {
                        withAnimation(reduceMotion ? .easeInOut(duration: 0.22) : .spring(response: 0.42, dampingFraction: 0.86)) {
                            showNowPlaying = false
                            nowPlayingDragProgress = 0
                        }
                    },
                    onDragProgressChange: { progress in
                        nowPlayingDragProgress = progress
                    },
                    onOpenArtist: { artist in
                        withAnimation(reduceMotion ? .easeInOut(duration: 0.22) : .spring(response: 0.42, dampingFraction: 0.86)) {
                            showNowPlaying = false
                            nowPlayingDragProgress = 0
                        }
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 180_000_000)
                            pushedArtistFromNowPlaying = artist
                        }
                    }
                )
                .ignoresSafeArea()
                .offset(y: showNowPlaying ? 0 : rootHeight + 60)
                .opacity(showNowPlaying ? 1 : 0)
                .allowsHitTesting(showNowPlaying)
                .zIndex(50)
            }

            if let banner = PlaybackDiagnosticsStore.shared.activeBanner {
                VStack {
                    HStack(spacing: 10) {
                        Image(systemName: banner.kind.symbolName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.surAccent)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(banner.kind.shortBadge.uppercased())
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Color.surAccent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.surAccent.opacity(0.16), in: Capsule())
                                Text(banner.trackTitle)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }
                            Text(banner.message)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 4)
                        Button("Retry") {
                            Haptics.light()
                            player.retryCurrentTrack()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.surAccent, in: Capsule())

                        Button {
                            Haptics.selection()
                            PlaybackDiagnosticsStore.shared.clearBanner()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 24)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.24), radius: 14, y: 6)
                    .padding(.horizontal, 16)
                    .padding(.top, max(8, windowSafeAreaInsets.top + 6))
                    Spacer()
                }
                .zIndex(90)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { rootHeight = geo.size.height }
                    .onChange(of: geo.size.height) { _, h in rootHeight = h }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView(isPresented: $showOnboarding)
                .interactiveDismissDisabled()
        }
        .onAppear {
            if !preferences.hasCompletedOnboarding {
                showOnboarding = true
            }
        }
    }

    @available(iOS 26.1, *)
    private var nativeLiquidGlassRoot: some View {
        TabView(selection: $selectedTab) {
            Tab("Home", systemImage: "house.fill", value: SurTab.home) {
                NavigationStack {
                    HomeView(library: library, player: player)
                        .navigationDestination(item: $pushedArtistFromNowPlaying) { artist in
                            ArtistDetailView(artist: artist, library: library, player: player)
                        }
                }
            }

            Tab("Stats", systemImage: "chart.bar.xaxis", value: SurTab.stats) {
                NavigationStack {
                    StatsView(library: library, player: player)
                        .navigationDestination(item: $pushedArtistFromNowPlaying) { artist in
                            ArtistDetailView(artist: artist, library: library, player: player)
                        }
                }
            }

            Tab("Library", systemImage: "music.note.list", value: SurTab.library) {
                NavigationStack {
                    LibraryView(library: library, player: player)
                        .navigationDestination(item: $pushedArtistFromNowPlaying) { artist in
                            ArtistDetailView(artist: artist, library: library, player: player)
                        }
                }
            }
        }
        .tint(preferences.accentTheme.color)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: player.currentTrack != nil) {
            NativeBottomAccessoryMiniPlayer(player: player) {
                Haptics.light()
                withAnimation(reduceMotion ? .easeInOut(duration: 0.22) : .spring(response: 0.44, dampingFraction: 0.86)) {
                    nowPlayingDragProgress = 0
                    showNowPlaying = true
                }
            }
        }
    }

    private var legacyLiquidGlassRoot: some View {
        let p = player.currentTrack != nil ? min(1, max(0, scrollCollapse.collapseProgress)) : 0
        let navFade = min(1, max(0, p / 0.5))
        let pillAppear = min(1, max(0, (p - 0.3) / 0.5))

        let miniBottomPadding: CGFloat = expandedMiniLift - ((expandedMiniLift - compactBottomMargin) * p)
        let miniLeadingPadding: CGFloat = compactStartMargin + ((compactPillSize + compactGap) * p)

        return ZStack(alignment: .bottomLeading) {
            TabView(selection: $selectedTab) {
                NavigationStack {
                    HomeView(library: library, player: player, scrollCollapse: scrollCollapse)
                        .navigationDestination(item: $pushedArtistFromNowPlaying) { artist in
                            ArtistDetailView(artist: artist, library: library, player: player)
                        }
                }
                .toolbar(.hidden, for: .tabBar)
                .tag(SurTab.home)

                NavigationStack {
                    StatsView(library: library, player: player)
                        .navigationDestination(item: $pushedArtistFromNowPlaying) { artist in
                            ArtistDetailView(artist: artist, library: library, player: player)
                        }
                }
                .toolbar(.hidden, for: .tabBar)
                .tag(SurTab.stats)

                NavigationStack {
                    LibraryView(library: library, player: player, scrollCollapse: scrollCollapse)
                        .navigationDestination(item: $pushedArtistFromNowPlaying) { artist in
                            ArtistDetailView(artist: artist, library: library, player: player)
                        }
                }
                .toolbar(.hidden, for: .tabBar)
                .tag(SurTab.library)
            }
            .environment(\.scrollCollapse, scrollCollapse)
            .onChange(of: selectedTab) { _, _ in
                scrollCollapse.resetSample()
                scrollCollapse.expand()
            }

            // Bottom Liquid Glass Chrome (anchored behind keyboard)
            bottomGlassChrome(
                p: p,
                navFade: navFade,
                pillAppear: pillAppear,
                miniBottomPadding: miniBottomPadding,
                miniLeadingPadding: miniLeadingPadding
            )
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
    }

    @ViewBuilder
    private func bottomGlassChrome(
        p: CGFloat,
        navFade: CGFloat,
        pillAppear: CGFloat,
        miniBottomPadding: CGFloat,
        miniLeadingPadding: CGFloat
    ) -> some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: compactGap) {
                bottomGlassChromeContent(
                    p: p,
                    navFade: navFade,
                    pillAppear: pillAppear,
                    miniBottomPadding: miniBottomPadding,
                    miniLeadingPadding: miniLeadingPadding
                )
            }
        } else {
            bottomGlassChromeContent(
                p: p,
                navFade: navFade,
                pillAppear: pillAppear,
                miniBottomPadding: miniBottomPadding,
                miniLeadingPadding: miniLeadingPadding
            )
        }
    }

    @ViewBuilder
    private func bottomGlassChromeContent(
        p: CGFloat,
        navFade: CGFloat,
        pillAppear: CGFloat,
        miniBottomPadding: CGFloat,
        miniLeadingPadding: CGFloat
    ) -> some View {
        ZStack(alignment: .bottomLeading) {
            // 1) Compact Centered Default iOS Liquid Glass Tab Capsule (tap either side or slide finger)
            if navFade < 0.99 {
                HStack {
                    Spacer(minLength: 0)

                    liquidGlassTabBar
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
                        .offset(x: -(72 * navFade))
                        .opacity(Double(1 - navFade))
                        .scaleEffect(1 - (0.28 * navFade), anchor: .bottom)

                    Spacer(minLength: 0)
                }
                .padding(.bottom, compactBottomMargin)
                .allowsHitTesting(navFade < 0.5)
            }

            // 2) Compact 56x56 Circular Nav Pill at bottom-leading when scrolled down
            if p > 0.01 {
                Button {
                    Haptics.selection()
                    scrollCollapse.expand()
                } label: {
                    Image(systemName: selectedTab.systemImage(selected: true))
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(preferences.accentTheme.color)
                        .frame(width: compactPillSize, height: compactPillSize)
                        .liquidGlassCircle()
                        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
                }
                .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.9))
                .frame(width: compactPillSize, height: compactPillSize)
                .padding(.leading, compactStartMargin)
                .padding(.bottom, compactBottomMargin)
                .opacity(Double(pillAppear))
                .scaleEffect(0.6 + (0.4 * pillAppear), anchor: .center)
                .allowsHitTesting(pillAppear > 0.4)
            }

            // 3) Apple Music Liquid Glass Mini Player — 62pt floating -> 56pt docked beside Nav Pill
            if player.currentTrack != nil {
                MiniPlayerPill(
                    player: player,
                    collapseProgress: p
                ) {
                    Haptics.light()
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.22) : .spring(response: 0.44, dampingFraction: 0.86)) {
                        nowPlayingDragProgress = 0
                        showNowPlaying = true
                    }
                }
                .padding(.leading, miniLeadingPadding)
                .padding(.trailing, compactStartMargin)
                .padding(.bottom, miniBottomPadding)
                .zIndex(1)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private var liquidGlassTabBar: some View {
        let tabs = SurTab.allCases
        let count = CGFloat(tabs.count)
        let innerWidth = navRailWidth - 8
        let segmentWidth = innerWidth / count
        let selectedIndex = CGFloat(tabs.firstIndex(of: selectedTab) ?? 0)
        let activeIndex = isDraggingTab ? tabDragProgress : selectedIndex
        let highlightedIndex = min(tabs.count - 1, max(0, Int(activeIndex.rounded())))
        let highlightedTab = tabs[highlightedIndex]

        return ZStack(alignment: .leading) {
            // Sliding Liquid Glass Droplet Lens
            liquidLensCapsule
                .frame(width: segmentWidth, height: compactPillSize - 8)
                .scaleEffect(x: isDraggingTab ? 1.10 : 1.0, y: isDraggingTab ? 1.06 : 1.0)
                .offset(x: activeIndex * segmentWidth)
                .animation(.spring(response: 0.30, dampingFraction: 0.78), value: selectedTab)
                .animation(.spring(response: 0.22, dampingFraction: 0.75), value: isDraggingTab)

            // Tab Labels (non-interactive; handled by unified tap+slide gesture below)
            HStack(spacing: 0) {
                ForEach(tabs, id: \.self) { tab in
                    let isSelected = highlightedTab == tab
                    VStack(spacing: 2) {
                        Image(systemName: tab.systemImage(selected: isSelected))
                            .font(.system(size: 18, weight: isSelected ? .semibold : .medium))
                        Text(tab.title)
                            .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? preferences.accentTheme.color : .primary.opacity(0.75))
                    .frame(width: segmentWidth, height: compactPillSize - 8)
                }
            }
            .allowsHitTesting(false)
        }
        .padding(4)
        .frame(width: navRailWidth, height: compactPillSize)
        .liquidGlassCapsule()
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if abs(value.translation.width) > 6 {
                        if !isDraggingTab {
                            isDraggingTab = true
                            Haptics.light()
                        }
                        let raw = (value.location.x - 4 - (segmentWidth / 2)) / segmentWidth
                        let clamped = min(count - 1, max(0, raw))
                        if Int(tabDragProgress.rounded()) != Int(clamped.rounded()) {
                            Haptics.selection()
                        }
                        tabDragProgress = clamped
                    }
                }
                .onEnded { value in
                    let targetIndex: Int
                    if isDraggingTab {
                        targetIndex = min(tabs.count - 1, max(0, Int(tabDragProgress.rounded())))
                    } else {
                        let raw = Int((value.location.x - 4) / segmentWidth)
                        targetIndex = min(tabs.count - 1, max(0, raw))
                    }
                    let targetTab = tabs[targetIndex]
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.80)) {
                        isDraggingTab = false
                        if selectedTab != targetTab {
                            Haptics.selection()
                            selectedTab = targetTab
                        }
                        tabDragProgress = CGFloat(targetIndex)
                    }
                }
        )
    }

    @ViewBuilder
    private var liquidLensCapsule: some View {
        if #available(iOS 26.0, *) {
            Capsule()
                .fill(Color.white.opacity(0.08))
                .glassEffect(.regular, in: Capsule())
        } else {
            Capsule()
                .fill(Color.primary.opacity(0.12))
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6)
                )
        }
    }
}
