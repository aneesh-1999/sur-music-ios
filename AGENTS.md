# Sur Music for iOS (`SurMusicIOS`) — Agent & Project Guide

## Project Identity
- **App Name:** Sur Music
- **Platform:** iOS 17.0+ (iPhone native, Swift 5.9+, SwiftUI)
- **Bundle ID:** `com.aneesh.SurMusic`
- **Workspace Folder:** `/Users/anildallakoti/music/SurMusicIOS`
- **Companion macOS Repo (READ-ONLY REFERENCE):** `/Users/anildallakoti/music/AppleMusicClone`

## Hard Rules
1. **Never modify `/Users/anildallakoti/music/AppleMusicClone`** while working on `SurMusicIOS`. The macOS project is strictly separate.
2. **No emojis in UI text or Settings** — use crisp SF Symbols (`Image(systemName:)`) and clean typography.
3. **Liquid Glass Design Language** — consistent glass materials (`.ultraThinMaterial`, subtle hairline borders, smooth animations), 5 Surface Themes (`System`, `Dark`, `Plain Black OLED`, `Midnight Glass`, `Light`), and 5 live Accent Colors (`Electric Violet #7C5CFF`, `Aurora Teal`, `Sunset Coral`, `Cobalt Blue`, `Crimson`).
4. **Logo-Free Modern Loaders** — use the orbital Liquid Glass sonic ring / 5-bar equalizer loader and shimmer skeletons (no app logo inside loaders).
5. **Cross-Platform Backup Compatibility** — keep `.surmusicbackup` JSON schema compatible with Sur Music for macOS so users can move favorites, playlists, followed artists, stats, and settings seamlessly via the iOS Files app.
6. **iOS-First Ergonomics** — thumb-friendly bottom `TabView` (`Home`, `Search`, `Library`, `Settings`), floating Liquid Glass `MiniPlayerPill` above the tab bar, interactive swipe-down `NowPlayingSheet`, `AVAudioSession` background playback, Lock Screen / Control Center (`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`), AirPlay (`AVRoutePickerView`), and haptics.

## Architecture Map
- `SurMusicIOS/Models/MusicModels.swift` — `Track`, `Album`, `Artist`, `Playlist`, `RepeatMode`, `ListeningStats`
- `SurMusicIOS/Services/`
  - `AppPreferences.swift` — Persisted themes, accents, playback speed, crossfade, lyric offsets, saved timeline
  - `AudioPlayerEngine.swift` — iOS `AVPlayer` + `AVAudioSession` (`.playback`) + Lock Screen + Crossfade + Timeline Save/Resume
  - `LastWaveOnlineService.swift` — InnerTube browse/search/charts/artist catalog/stream resolver
  - `LyricsService.swift` — LRCLIB synced & word-by-word karaoke lyrics fetcher
  - `CanvasService.swift` — Motion artwork fetcher
  - `EqualizerEngine.swift` — 10-band `AVAudioUnitEQ` + AutoEQ presets
  - `MusicLibraryStore.swift` — Offline `.m4a` downloads, Favorites, Playlists, History, `.surmusicbackup`
  - `PlaylistImportService.swift` — Spotify / Apple Music / CSV / TXT / M3U parser
  - `VoiceSearchRecognizer.swift` — iOS `SFSpeechRecognizer` voice search
- `SurMusicIOS/Views/`
  - `RootTabView.swift`, `MiniPlayerPill.swift`, `NowPlayingSheet.swift`
  - `LyricsKaraokeView.swift`, `SyncedVideoView.swift`, `CanvasMotionView.swift`
  - `HomeView.swift`, `SearchView.swift`, `LibraryView.swift`, `ArtistDetailView.swift`
  - `EqualizerSheet.swift`, `LyricShareCardView.swift`, `SettingsView.swift`, `OnboardingView.swift`
  - `ArtworkView.swift`, `SurMusicLoaderView.swift`

## Build & Verification
```bash
# Build for iOS Simulator
xcodebuild -project SurMusicIOS.xcodeproj -scheme SurMusicIOS -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## Developer & Links
- **Developer:** Aneesh Dallakoti (`https://github.com/Anishddc`, `https://anishdallakoti.com.np`, `@iam_aneesh.d`)
- **Official Website:** `https://aneesh-1999.github.io/sur-music/`
