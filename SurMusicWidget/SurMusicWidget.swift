import ActivityKit
import SwiftUI
import WidgetKit

// MARK: - Timeline Provider

struct SurWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: SurWidgetSnapshot
}

struct SurWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> SurWidgetEntry {
        SurWidgetEntry(date: Date(), snapshot: .empty)
    }

    func getSnapshot(in context: Context, completion: @escaping (SurWidgetEntry) -> Void) {
        completion(SurWidgetEntry(date: Date(), snapshot: SurWidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SurWidgetEntry>) -> Void) {
        let entry = SurWidgetEntry(date: Date(), snapshot: SurWidgetSnapshotStore.load())
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

// MARK: - Shared Artwork View

private struct WidgetArtworkView: View {
    let fileName: String?
    let accent: Color
    var cornerRadius: CGFloat = 12

    var body: some View {
        Group {
            if let uiImage = SurWidgetSnapshotStore.loadArtwork(fileName: fileName) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [accent.opacity(0.6), Color(white: 0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "music.note")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: - Now Playing Widget

struct SurNowPlayingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SurWidgetEntry

    var body: some View {
        let snapshot = entry.snapshot
        let accent = snapshot.accentColor
        let track = snapshot.nowPlaying

        Group {
            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        WidgetArtworkView(fileName: track?.artworkFileName, accent: accent, cornerRadius: 12)
                            .frame(width: 56, height: 56)
                        Spacer()
                        Image(systemName: snapshot.isPlaying ? "waveform" : "play.circle.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(accent)
                    }

                    Spacer(minLength: 0)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track?.title ?? "Sur Music")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text(track?.artist ?? "Tap to listen")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                }
                .padding(14)
                .widgetURL(URL(string: "surmusic://nowplaying"))
            } else {
                HStack(spacing: 14) {
                    WidgetArtworkView(fileName: track?.artworkFileName, accent: accent, cornerRadius: 16)
                        .frame(width: 96, height: 96)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Image(systemName: snapshot.isPlaying ? "waveform" : "music.note")
                                .font(.caption2.weight(.bold))
                            Text(snapshot.isPlaying ? "NOW PLAYING" : "READY TO PLAY")
                                .font(.caption2.weight(.bold))
                                .tracking(0.6)
                        }
                        .foregroundStyle(accent)

                        Text(track?.title ?? "Nothing Playing")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)

                        Text(track?.artist ?? "Open Sur Music to start")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        HStack(spacing: 10) {
                            if let playURL = URL(string: "surmusic://toggle-play") {
                                Link(destination: playURL) {
                                    Label(snapshot.isPlaying ? "Pause" : "Play", systemImage: snapshot.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(accent, in: Capsule())
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .widgetURL(URL(string: "surmusic://nowplaying"))
            }
        }
        .containerBackground(for: .widget) {
            ZStack {
                Color.black
                RadialGradient(
                    colors: [accent.opacity(0.38), .clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: 240
                )
            }
        }
    }
}

struct SurNowPlayingWidget: Widget {
    let kind = "SurNowPlayingWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SurWidgetProvider()) { entry in
            SurNowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName("Now Playing")
        .description("See the current track and jump back into playback.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Quick Picks Widget

struct SurQuickPicksWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SurWidgetEntry

    var body: some View {
        let snapshot = entry.snapshot
        let accent = snapshot.accentColor
        let maxItems = family == .systemLarge ? 4 : 2
        let items = Array(snapshot.quickPicks.prefix(maxItems))

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Quick Picks")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: "sparkles")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(accent)
            }

            if items.isEmpty {
                Spacer()
                HStack {
                    Spacer()
                    VStack(spacing: 6) {
                        Image(systemName: "music.note.list")
                            .font(.title2)
                            .foregroundStyle(accent)
                        Text("Play a song in Sur Music to populate Quick Picks")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                            .multilineTextAlignment(.center)
                    }
                    Spacer()
                }
                Spacer()
            } else {
                let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(items) { item in
                        if let url = playURL(for: item) {
                            Link(destination: url) {
                                quickPickTile(item, accent: accent)
                            }
                        } else {
                            quickPickTile(item, accent: accent)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(14)
        .containerBackground(for: .widget) {
            ZStack {
                Color.black
                RadialGradient(
                    colors: [accent.opacity(0.28), .clear],
                    center: .topTrailing,
                    startRadius: 10,
                    endRadius: 280
                )
            }
        }
    }

    private func quickPickTile(_ item: SurWidgetTrackItem, accent: Color) -> some View {
        HStack(spacing: 8) {
            WidgetArtworkView(fileName: item.artworkFileName, accent: accent, cornerRadius: 8)
                .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(item.artist)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func playURL(for item: SurWidgetTrackItem) -> URL? {
        var comps = URLComponents()
        comps.scheme = "surmusic"
        comps.host = "play"
        var query = [URLQueryItem(name: "id", value: item.id)]
        if let videoId = item.videoId {
            query.append(URLQueryItem(name: "videoId", value: videoId))
        }
        comps.queryItems = query
        return comps.url
    }
}

struct SurQuickPicksWidget: Widget {
    let kind = "SurQuickPicksWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SurWidgetProvider()) { entry in
            SurQuickPicksWidgetView(entry: entry)
        }
        .configurationDisplayName("Quick Picks")
        .description("Start playing your recent and favorite tracks in one tap.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

// MARK: - Dynamic Island & Lock Screen Live Activity

struct SurNowPlayingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SurPlaybackActivityAttributes.self) { context in
            let state = context.state
            let accent = state.accentColor
            HStack(spacing: 12) {
                WidgetArtworkView(fileName: state.artworkFileName, accent: accent, cornerRadius: 12)
                    .frame(width: 52, height: 52)

                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(state.artist)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                    if let lyric = state.lyricLine, !lyric.isEmpty {
                        Text(lyric)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(accent)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if let toggleURL = URL(string: "surmusic://toggle-play") {
                    Link(destination: toggleURL) {
                        Image(systemName: state.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(accent)
                    }
                }
            }
            .padding(14)
            .activityBackgroundTint(.black.opacity(0.88))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(URL(string: "surmusic://nowplaying"))
        } dynamicIsland: { context in
            let state = context.state
            let accent = state.accentColor
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    WidgetArtworkView(fileName: state.artworkFileName, accent: accent, cornerRadius: 12)
                        .frame(width: 52, height: 52)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: state.isPlaying ? "waveform" : "pause.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(accent)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(state.artist)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 12) {
                        if let prevURL = URL(string: "surmusic://previous") {
                            Link(destination: prevURL) {
                                Image(systemName: "backward.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .frame(width: 36, height: 32)
                                    .background(.white.opacity(0.12), in: Capsule())
                            }
                        }
                        if let toggleURL = URL(string: "surmusic://toggle-play") {
                            Link(destination: toggleURL) {
                                Label(state.isPlaying ? "Pause" : "Play", systemImage: state.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 7)
                                    .background(accent, in: Capsule())
                            }
                        }
                        if let nextURL = URL(string: "surmusic://next") {
                            Link(destination: nextURL) {
                                Image(systemName: "forward.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .frame(width: 36, height: 32)
                                    .background(.white.opacity(0.12), in: Capsule())
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                WidgetArtworkView(fileName: state.artworkFileName, accent: accent, cornerRadius: 6)
                    .frame(width: 22, height: 22)
            } compactTrailing: {
                Image(systemName: state.isPlaying ? "waveform" : "music.note")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(accent)
            } minimal: {
                WidgetArtworkView(fileName: state.artworkFileName, accent: accent, cornerRadius: 11)
                    .frame(width: 22, height: 22)
            }
            .widgetURL(URL(string: "surmusic://nowplaying"))
        }
    }
}

// MARK: - Bundle

@main
struct SurMusicWidgetBundle: WidgetBundle {
    var body: some Widget {
        SurNowPlayingWidget()
        SurQuickPicksWidget()
        SurNowPlayingLiveActivity()
    }
}
