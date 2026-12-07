# Sur Music for iPhone (`SurMusicIOS`) — Implementation Plan

1. **Phase 1 — Project Scaffold & Docs**
   - Standalone folder `/Users/anildallakoti/music/SurMusicIOS` (zero changes to macOS repo).
   - `AGENTS.md`, `PLAN.md`, `.gitignore`, `Info.plist`, `Assets.xcassets` (`AppIcon` from Sur Music logo), and `SurMusicIOS.xcodeproj`.
2. **Phase 2 — Core Models & Services**
   - Port `MusicModels`, `AppPreferences`, `LastWaveOnlineService`, `LyricsService`, `CanvasService`, `EqualizerEngine`, `MusicLibraryStore`, `PlaylistImportService`, and `VoiceSearchRecognizer` cleanly for iOS (`UIKit`/`AVFoundation`).
3. **Phase 3 — iOS Audio Engine**
   - `AudioPlayerEngine` with `AVAudioSession` (`.playback` background audio), call-interruption & headphone-unplug handling, Lock Screen / Control Center (`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`), crossfade, playback speed, sleep timer, and exact timeline save & resume.
4. **Phase 4 — Native Liquid Glass iPhone UI**
   - `RootTabView` (`Home`, `Search`, `Library`, `Settings`) + Floating `MiniPlayerPill` + Swipe-down `NowPlayingSheet` (Artwork / Synced Video / 60fps Word-by-Word LRCLIB Karaoke / Up Next / AirPlay).
   - `HomeView`, `SearchView`, `LibraryView`, `ArtistDetailView`, `EqualizerSheet`, `LyricShareCardView` (iOS Share Sheet), `SettingsView` (Files app `.surmusicbackup`, About & Developer), `OnboardingView`, and logo-free `SurMusicLoaderView`.
5. **Phase 5 — Build & Simulator Verification**
   - Verify clean `xcodebuild` for `iOS Simulator` and confirm `/Users/anildallakoti/music/AppleMusicClone` has zero uncommitted changes.
