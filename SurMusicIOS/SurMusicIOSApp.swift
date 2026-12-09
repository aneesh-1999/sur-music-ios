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
                }
        }
    }

    private func wirePlayerCallbacks() {
        player.onTrackPlayed = { track in
            library.recordPlayback(of: track)
        }
    }
}
