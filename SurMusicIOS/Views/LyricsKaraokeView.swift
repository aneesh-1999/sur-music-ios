import SwiftUI

/// LastWave-inspired 60fps karaoke lyrics view for iPhone:
/// - Smooth word-by-word OR line-progress wipe + soft bloom glow on the active line
/// - Top & bottom soft gradient fade mask (no hard box edges)
/// - Past / Active / Future depth-of-field blur & opacity
/// - Auto-scroll pause when user scrolls manually + 1-tap "Resume Sync" pill
struct LyricsKaraokeView: View {
    let track: Track
    @Bindable var player: AudioPlayerEngine
    @Binding var isImmersive: Bool
    @Binding var isScrolledToTop: Bool
    var isTransitioning: Bool = false
    var offsetVersion: Int = 0
    var onUserInteraction: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var baseActiveSize: CGFloat = 32
    @ScaledMetric(relativeTo: .title2) private var baseInactiveSize: CGFloat = 27
    @ScaledMetric(relativeTo: .title2) private var plainLyricSize: CGFloat = 24
    @State private var result: LyricsResult?
    @State private var isLoading = true
    @State private var timingOffset: TimeInterval = 0
    @State private var showShareCard = false
    @State private var userPausedAutoScroll = false
    @State private var autoScrollResumeTask: Task<Void, Never>?
    @State private var translatedLines: [Int: String] = [:]
    @State private var preferences = AppPreferences.shared

    var body: some View {
        VStack(spacing: 8) {
            if isLoading {
                Spacer()
                SurMusicLoaderView(title: "Fetching Lyrics...", compact: true)
                Spacer()
            } else if let result, result.isSynced, !result.lines.isEmpty {
                let effectiveTime = player.currentTime + timingOffset
                let activeIndex = activeLineIndex(for: effectiveTime, lines: result.lines)

                ZStack(alignment: .bottom) {
                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: 24) {
                                ForEach(Array(result.lines.enumerated()), id: \.element.id) { idx, line in
                                    let isActive = idx == activeIndex
                                    let isPast = idx < activeIndex
                                    let distance = abs(idx - activeIndex)
                                    let nextTime = nextLineTime(after: idx, in: result.lines)

                                    Button {
                                        Haptics.selection()
                                        userPausedAutoScroll = false
                                        onUserInteraction?()
                                        if let t = line.time {
                                            player.seek(to: max(0, t - timingOffset))
                                        }
                                    } label: {
                                        lyricRow(
                                            line: line,
                                            isActive: isActive,
                                            isPast: isPast,
                                            distance: distance,
                                            nextLineTime: nextTime
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .id(line.id)
                                }
                            }
                            .padding(.top, 16)
                            .padding(.bottom, 180)
                        }
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 12)
                                .onChanged { _ in
                                    pauseAutoScrollTemporarily()
                                }
                        )
                        .modifier(ScrollAtTopObserver(isAtTop: $isScrolledToTop))
                        .onChange(of: activeIndex) { _, newIdx in
                            guard !userPausedAutoScroll, !isTransitioning, result.lines.indices.contains(newIdx) else { return }
                            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.48, dampingFraction: 0.86)) {
                                proxy.scrollTo(result.lines[newIdx].id, anchor: UnitPoint(x: 0.5, y: 0.28))
                            }
                        }
                        .onChange(of: isTransitioning) { wasTransitioning, nowTransitioning in
                            guard wasTransitioning, !nowTransitioning, !userPausedAutoScroll, result.lines.indices.contains(activeIndex) else { return }
                            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.48, dampingFraction: 0.86)) {
                                proxy.scrollTo(result.lines[activeIndex].id, anchor: UnitPoint(x: 0.5, y: 0.28))
                            }
                        }
                        .onAppear {
                            if !isTransitioning, result.lines.indices.contains(activeIndex) {
                                proxy.scrollTo(result.lines[activeIndex].id, anchor: UnitPoint(x: 0.5, y: 0.28))
                            }
                        }
                    }
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.10),
                                .init(color: .black, location: 0.88),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    if !isImmersive && userPausedAutoScroll {
                        Button {
                            Haptics.selection()
                            userPausedAutoScroll = false
                        } label: {
                            Label("Resume Sync", systemImage: "arrow.up.and.down.circle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        .padding(.bottom, 8)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
            } else if let result, !result.lines.isEmpty {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(result.lines) { line in
                            Text(line.text)
                                .font(.system(size: isImmersive ? plainLyricSize + 3 : plainLyricSize, weight: .bold))
                                .lineSpacing(4)
                                .foregroundStyle(.white.opacity(0.92))
                                .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.vertical, 24)
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.08),
                            .init(color: .black, location: 0.90),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            } else {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "quote.bubble")
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.55))
                    Text("No lyrics available for this track")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if isImmersive {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        Haptics.selection()
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
                            isImmersive = false
                        }
                        onUserInteraction?()
                    }
            }
        }
        .task(id: track.id) {
            isLoading = true
            userPausedAutoScroll = false
            translatedLines = [:]
            timingOffset = preferences.effectiveLyricsOffsetMs(for: track) / 1000.0
            result = await LyricsService.shared.fetchLyrics(title: track.title, artist: track.artist, duration: track.duration)
            isLoading = false
            await refreshTranslation()
        }
        .task(id: preferences.lyricsTranslationLanguage) {
            await refreshTranslation()
        }
        .onChange(of: offsetVersion) { _, _ in
            timingOffset = preferences.effectiveLyricsOffsetMs(for: track) / 1000.0
        }
    }

    private func refreshTranslation() async {
        let lang = preferences.lyricsTranslationLanguage
        guard !lang.isEmpty, let lines = result?.lines, !lines.isEmpty else {
            translatedLines = [:]
            return
        }
        let map = await LyricsService.shared.translate(lines: lines, targetLanguage: lang)
        if preferences.lyricsTranslationLanguage == lang {
            translatedLines = map
        }
    }

    @ViewBuilder
    private func lyricRow(
        line: LyricLine,
        isActive: Bool,
        isPast: Bool,
        distance: Int,
        nextLineTime: TimeInterval?
    ) -> some View {
        let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)

        let activeFontSize = isImmersive ? baseActiveSize + 3 : baseActiveSize
        let inactiveFontSize = isImmersive ? baseInactiveSize + 2 : baseInactiveSize

        if trimmed.isEmpty {
            // Instrumental break indicator (three pulsing dots)
            if isActive {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !player.isPlaying || isTransitioning || reduceMotion)) { _ in
                    let effectiveTime = player.livePlaybackTime + timingOffset
                    HStack(spacing: 8) {
                        ForEach(0..<3, id: \.self) { i in
                            let pulse = reduceMotion ? 0.65 : (sin(effectiveTime * 3.2 + Double(i) * 0.9) * 0.5 + 0.5)
                            Circle()
                                .fill(Color.white.opacity(0.45 + pulse * 0.55))
                                .frame(width: 9, height: 9)
                                .scaleEffect(reduceMotion ? 1.0 : (0.85 + pulse * 0.25))
                        }
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                EmptyView()
            }
        } else if isActive {
            VStack(alignment: .leading, spacing: 4) {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !player.isPlaying || isTransitioning || reduceMotion)) { _ in
                    let effectiveTime = player.livePlaybackTime + timingOffset
                    activeKaraokeText(line: line, effectiveTime: effectiveTime, nextLineTime: nextLineTime)
                        .font(.system(size: activeFontSize, weight: .bold))
                        .lineSpacing(4)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .scaleEffect(reduceMotion ? 1.0 : 1.03, anchor: .leading)
                        .shadow(color: .black.opacity(0.32), radius: 4, y: 1)
                        .shadow(color: .white.opacity(0.22), radius: 8, y: 0)
                }
                if preferences.lyricsRomanizeEnabled, let romanized = LyricsService.romanize(line.text) {
                    Text(romanized)
                        .font(.system(size: max(14, activeFontSize * 0.52), weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .multilineTextAlignment(.leading)
                }
                if let translated = translatedLines[line.id] {
                    Text(translated)
                        .font(.system(size: max(14, activeFontSize * 0.54), weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.84))
                        .multilineTextAlignment(.leading)
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.82), value: isActive)
        } else {
            let alpha: Double = isPast
                ? max(0.20, 0.34 - Double(distance) * 0.05)
                : max(0.24, 0.50 - Double(distance) * 0.07)
            let blurAmount: CGFloat = (!reduceMotion && distance <= 5) ? min(2.6, CGFloat(distance) * 0.62) : 0

            VStack(alignment: .leading, spacing: 3) {
                Text(line.text)
                    .font(.system(size: inactiveFontSize, weight: .bold))
                    .lineSpacing(3)
                    .foregroundStyle(Color.white.opacity(alpha))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if preferences.lyricsRomanizeEnabled, let romanized = LyricsService.romanize(line.text) {
                    Text(romanized)
                        .font(.system(size: max(12, inactiveFontSize * 0.5), weight: .medium))
                        .foregroundStyle(Color.white.opacity(alpha * 0.8))
                        .multilineTextAlignment(.leading)
                }
                if let translated = translatedLines[line.id] {
                    Text(translated)
                        .font(.system(size: max(12, inactiveFontSize * 0.52), weight: .medium))
                        .foregroundStyle(Color.white.opacity(alpha * 0.85))
                        .multilineTextAlignment(.leading)
                }
            }
            .scaleEffect(reduceMotion ? 1.0 : 0.96, anchor: .leading)
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            .blur(radius: blurAmount)
            .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.82), value: isActive)
        }
    }

    @ViewBuilder
    private func activeKaraokeText(
        line: LyricLine,
        effectiveTime: TimeInterval,
        nextLineTime: TimeInterval?
    ) -> some View {
        if !line.words.isEmpty && AppPreferences.shared.lyricsWordByWord {
            // Word-by-word progressive fill
            wordSyncedText(words: line.words, effectiveTime: effectiveTime)
        } else if let start = line.time {
            // LastWave-style smooth line-progress wipe when only line timestamps exist
            let end = nextLineTime ?? (start + 4.0)
            let span = max(0.6, end - start)
            let progress = min(1.0, max(0.0, (effectiveTime - start) / span))
            let edge = max(0.02, min(0.98, progress))

            Text(line.text)
                .foregroundStyle(
                    LinearGradient(
                        stops: [
                            .init(color: .white, location: max(0, edge - 0.08)),
                            .init(color: .white.opacity(0.45), location: min(1, edge + 0.08))
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        } else {
            Text(line.text).foregroundStyle(.white)
        }
    }

    private func wordSyncedText(words: [LyricWord], effectiveTime: TimeInterval) -> Text {
        var composed = Text("")
        for (i, word) in words.enumerated() {
            let spacer = i == 0 ? "" : " "
            let isSung = effectiveTime >= word.time
            composed = composed + Text(spacer + word.text)
                .foregroundStyle(isSung ? Color.white : Color.white.opacity(0.38))
        }
        return composed
    }

    private func pauseAutoScrollTemporarily() {
        onUserInteraction?()
        withAnimation(.easeOut(duration: 0.2)) {
            userPausedAutoScroll = true
        }
        autoScrollResumeTask?.cancel()
        autoScrollResumeTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                userPausedAutoScroll = false
            }
        }
    }

    private func activeLineIndex(for time: TimeInterval, lines: [LyricLine]) -> Int {
        var idx = 0
        for (i, line) in lines.enumerated() {
            if let t = line.time, t <= time { idx = i } else if line.time != nil { break }
        }
        return idx
    }

    private func nextLineTime(after index: Int, in lines: [LyricLine]) -> TimeInterval? {
        guard index + 1 < lines.count else { return nil }
        for i in (index + 1)..<lines.count {
            if let t = lines[i].time { return t }
        }
        return nil
    }
}
