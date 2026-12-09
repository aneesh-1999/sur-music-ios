import SwiftUI

@available(iOS 26.0, *)
struct NativeBottomAccessoryMiniPlayer: View {
    @Bindable var player: AudioPlayerEngine
    var onTap: () -> Void

    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        MiniPlayerPill(
            player: player,
            collapseProgress: placement == .inline ? 1.0 : 0.0,
            isNativeBottomAccessory: true,
            onTap: onTap
        )
    }
}

/// Apple Music iOS 26/27 Liquid Glass floating mini-player.
/// Expanded height = 62pt; Docked height = 56pt (exact match with `compactPillSize` = 56pt).
struct MiniPlayerPill: View {
    @Bindable var player: AudioPlayerEngine
    var collapseProgress: CGFloat = 0
    var isNativeBottomAccessory: Bool = false
    var onTap: () -> Void

    @State private var palette: ArtworkPalette = .fallback
    @State private var dragOffsetX: CGFloat = 0
    @State private var syncedLines: [LyricLine] = []

    var body: some View {
        if let track = player.currentTrack {
            let p = min(1, max(0, collapseProgress))
            let cardHeight: CGFloat = 62 - (6 * p)       // 62pt floating -> 56pt docked
            let cornerRadius: CGFloat = 28               // True Apple Music Liquid Glass capsule
            let artworkSize: CGFloat = 42 - (4 * p)      // 42pt -> 38pt
            let controlScale: CGFloat = 1.0 - (0.08 * p) // 1.0 -> 0.92

            HStack(spacing: 11 - (2 * p)) {
                // Clean Apple Music rounded-square artwork
                ArtworkView(track: track, cornerRadius: 10)
                    .frame(width: artworkSize, height: artworkSize)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 5, y: 2)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let lyricLine = activeMiniLyricLine(for: player.currentTime) {
                        Text(lyricLine)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary.opacity(0.90))
                            .lineLimit(1)
                    } else {
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Apple Music style minimal Play/Pause + Next icons
                HStack(spacing: 2) {
                    Button {
                        Haptics.light()
                        player.togglePlayPause()
                    } label: {
                        ZStack {
                            if player.isLoadingStream {
                                ProgressView()
                                    .tint(.primary)
                                    .scaleEffect(0.8)
                            } else {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 19, weight: .semibold))
                                    .foregroundStyle(.primary)
                            }
                        }
                        .frame(width: 38, height: 38)
                        .contentShape(Circle())
                    }
                    .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                    .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.86))
                    .scaleEffect(controlScale)

                    Button {
                        Haptics.light()
                        player.playNext()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 38, height: 38)
                            .contentShape(Circle())
                    }
                    .accessibilityLabel("Next Track")
                    .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.86))
                    .scaleEffect(controlScale)
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .padding(.vertical, isNativeBottomAccessory ? 6 : 0)
            .frame(height: isNativeBottomAccessory ? nil : cardHeight)
            .overlay(alignment: .bottom) {
                if !isNativeBottomAccessory {
                    // Subtle hairline progress bar inside the bottom capsule edge
                    GeometryReader { geo in
                        let pct = player.duration > 0 ? min(1, max(0, player.currentTime / player.duration)) : 0
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.08))
                            Capsule()
                                .fill(Color.primary.opacity(0.45))
                                .frame(width: geo.size.width * pct)
                        }
                    }
                    .frame(height: 2)
                    .padding(.horizontal, 20)
                    .opacity(Double(1 - 0.35 * p))
                }
            }
            .modifier(MiniPlayerChromeModifier(isNativeBottomAccessory: isNativeBottomAccessory))
            .offset(x: dragOffsetX)
            .contentShape(Capsule())
            .onTapGesture {
                onTap()
            }
            .gesture(
                DragGesture(minimumDistance: 16)
                    .onChanged { value in
                        if abs(value.translation.width) > abs(value.translation.height) {
                            dragOffsetX = value.translation.width * 0.45
                        }
                    }
                    .onEnded { value in
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                            dragOffsetX = 0
                        }
                        if value.translation.height < -24 && abs(value.translation.width) < 60 {
                            onTap()
                        } else if value.translation.width < -55 {
                            Haptics.medium()
                            player.playNext()
                        } else if value.translation.width > 55 {
                            Haptics.medium()
                            player.playPrevious()
                        }
                    }
            )
            .task(id: track.videoId ?? track.id.uuidString) {
                palette = await ArtworkPaletteExtractor.shared.palette(for: track)
                if let res = await LyricsService.shared.fetchLyrics(title: track.title, artist: track.artist, duration: track.duration),
                   res.isSynced {
                    syncedLines = res.lines
                } else {
                    syncedLines = []
                }
            }
        }
    }

    private func activeMiniLyricLine(for time: TimeInterval) -> String? {
        guard player.isPlaying, !syncedLines.isEmpty else { return nil }
        var current: String?
        for line in syncedLines {
            if let t = line.time, t <= time {
                current = line.text
            } else if line.time != nil {
                break
            }
        }
        let trimmed = current?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

private struct MiniPlayerChromeModifier: ViewModifier {
    let isNativeBottomAccessory: Bool

    func body(content: Content) -> some View {
        if isNativeBottomAccessory {
            content
        } else {
            content
                .liquidGlassCapsule()
                .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
        }
    }
}
