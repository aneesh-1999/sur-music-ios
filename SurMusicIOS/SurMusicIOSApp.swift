import SwiftUI

@main
struct SurMusicIOSApp: App {
    @State private var library = MusicLibraryStore()
    @State private var player = AudioPlayerEngine()
    @State private var preferences = AppPreferences.shared

    var body: some Scene {
        WindowGroup {
            RootTabView(library: library, player: player)
                .tint(preferences.accentTheme.color)
                .preferredColorScheme(preferences.surfaceStyle.colorScheme)
                .onAppear {
                    #if DEBUG
                    LastWaveOnlineService.runArtistResolutionSelfChecks()
                    #endif
                    wirePlayerCallbacks()
                    if player.currentTrack == nil, let restored = library.recentlyPlayed.first {
                        player.restoreLastPlayedTrack(restored)
                    }
                    SurWidgetBridge.sync(player: player, library: library)
                }
                .onChange(of: player.currentTrack?.id) { _, _ in
                    SurWidgetBridge.sync(player: player, library: library)
                }
                .onChange(of: player.isPlaying) { _, _ in
                    SurWidgetBridge.sync(player: player, library: library)
                }
                .onChange(of: preferences.accentTheme) { _, _ in
                    SurWidgetBridge.sync(player: player, library: library)
                }
                .onOpenURL { url in
                    handleWidgetURL(url)
                }
        }
    }

    private func wirePlayerCallbacks() {
        player.onTrackPlayed = { track in
            library.recordPlayback(of: track)
            SurWidgetBridge.sync(player: player, library: library)
        }
    }

    private func handleWidgetURL(_ url: URL) {
        guard url.scheme == "surmusic" else { return }
        switch url.host {
        case "toggle-play":
            player.togglePlayPause()
        case "next":
            player.playNext()
        case "previous":
            player.playPrevious()
        case "play":
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let targetID = comps?.queryItems?.first(where: { $0.name == "id" })?.value
            let targetVideoID = comps?.queryItems?.first(where: { $0.name == "videoId" })?.value
            let pool = library.recentlyPlayed + library.tracks.filter(\.isFavorite) + library.tracks
            if let match = pool.first(where: {
                ($0.videoId != nil && $0.videoId == targetVideoID) || $0.id.uuidString == targetID
            }) {
                player.play(track: match, in: pool)
            }
        default:
            break
        }
    }
}
