import Foundation
import Observation
import SwiftUI

enum AccentTheme: String, CaseIterable, Identifiable, Sendable {
    case electricViolet = "Electric Violet"
    case auroraTeal = "Aurora Teal"
    case sunsetCoral = "Sunset Coral"
    case cobaltBlue = "Cobalt Blue"
    case crimson = "Crimson"
    case emeraldMint = "Emerald Mint"
    case amberGold = "Amber Gold"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .electricViolet: return Color(red: 124 / 255, green: 92 / 255, blue: 255 / 255)
        case .auroraTeal: return Color(red: 0 / 255, green: 210 / 255, blue: 184 / 255)
        case .sunsetCoral: return Color(red: 255 / 255, green: 107 / 255, blue: 53 / 255)
        case .cobaltBlue: return Color(red: 59 / 255, green: 130 / 255, blue: 246 / 255)
        case .crimson: return Color(red: 250 / 255, green: 36 / 255, blue: 60 / 255)
        case .emeraldMint: return Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255)
        case .amberGold: return Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)
        }
    }
}

enum AppSurfaceStyle: String, CaseIterable, Identifiable, Sendable {
    case system = "System"
    case dark = "Dark"
    case plainBlack = "Plain Black"
    case midnightGlass = "Midnight Glass"
    case light = "Light"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .plainBlack: return "Pure Black"
        default: return rawValue
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark, .plainBlack, .midnightGlass: return .dark
        }
    }

    var previewColor: Color {
        switch self {
        case .system: return Color.gray.opacity(0.45)
        case .dark: return Color(white: 0.14)
        case .plainBlack: return .black
        case .midnightGlass: return Color(red: 0.05, green: 0.06, blue: 0.14)
        case .light: return Color(white: 0.94)
        }
    }
}

enum LyricsFontScale: String, CaseIterable, Sendable {
    case compact = "Compact"
    case standard = "Standard"
    case large = "Large"

    var activeFontSize: CGFloat {
        switch self {
        case .compact: return 26
        case .standard: return 31
        case .large: return 36
        }
    }

    var inactiveFontSize: CGFloat {
        switch self {
        case .compact: return 20
        case .standard: return 23
        case .large: return 27
        }
    }
}

enum VideoQualityPreference: String, CaseIterable, Sendable {
    case highest = "Highest"
    case p1080 = "1080p HD"
    case p720 = "720p HD"
    case p480 = "480p"
    case p360 = "360p"

    var targetHeight: Int? {
        switch self {
        case .highest: return nil
        case .p1080: return 1080
        case .p720: return 720
        case .p480: return 480
        case .p360: return 360
        }
    }
}

/// Persistent user preferences for Sur Music.
@MainActor
@Observable
final class AppPreferences {
    static let shared = AppPreferences()

    private enum Keys {
        static let lyricsAutoScroll = "surmusic.lyricsAutoScroll"
        static let lyricsFontSize = "surmusic.lyricsFontSize"
        static let preferredVideoQuality = "surmusic.preferredVideoQuality"
        static let animatedCanvasEnabled = "surmusic.animatedCanvasEnabled"
        static let crossfadeSeconds = "surmusic.crossfadeSeconds"
        static let automixEnabled = "surmusic.automixEnabled"
        static let normalizeVolume = "surmusic.normalizeVolume"
        static let skipSilenceEnabled = "surmusic.skipSilenceEnabled"
        static let lyricsOffsetsMs = "surmusic.lyricsOffsetsMs"
        static let lyricsBaseCorrectionMs = "surmusic.lyricsBaseCorrectionMs"
        static let lyricsTranslationLanguage = "surmusic.lyricsTranslationLanguage"
        static let lyricsRomanizeEnabled = "surmusic.lyricsRomanizeEnabled"
        static let hasCompletedOnboarding = "surmusic.hasCompletedOnboarding"
        static let userDisplayName = "surmusic.userDisplayName"
        static let accentTheme = "surmusic.accentTheme"
        static let surfaceStyle = "surmusic.surfaceStyle"
        static let lyricsWordByWord = "surmusic.lyricsWordByWord"
        static let lastPlaybackTrackKey = "surmusic.lastPlaybackTrackKey"
        static let lastPlaybackTime = "surmusic.lastPlaybackTime"
        static let customVideoIDs = "surmusic.customVideoIDs"
        static let userAvatarData = "surmusic.userAvatarData"
        static let wavySeekBarEnabled = "surmusic.wavySeekBarEnabled"
        static let artworkThemingEnabled = "surmusic.artworkThemingEnabled"
        static let hapticsEnabled = "surmusic.hapticsEnabled"
    }

    var wavySeekBarEnabled: Bool {
        didSet {
            UserDefaults.standard.set(wavySeekBarEnabled, forKey: Keys.wavySeekBarEnabled)
        }
    }

    var lyricsAutoScroll: Bool {
        didSet {
            UserDefaults.standard.set(lyricsAutoScroll, forKey: Keys.lyricsAutoScroll)
        }
    }

    var lyricsFontSize: LyricsFontScale {
        didSet {
            UserDefaults.standard.set(lyricsFontSize.rawValue, forKey: Keys.lyricsFontSize)
        }
    }

    var preferredVideoQuality: VideoQualityPreference {
        didSet {
            UserDefaults.standard.set(preferredVideoQuality.rawValue, forKey: Keys.preferredVideoQuality)
        }
    }

    var animatedCanvasEnabled: Bool {
        didSet {
            UserDefaults.standard.set(animatedCanvasEnabled, forKey: Keys.animatedCanvasEnabled)
        }
    }

    /// Crossfade duration in seconds (0 = Off, 2, 3, 5, 8).
    var crossfadeSeconds: Double {
        didSet {
            UserDefaults.standard.set(crossfadeSeconds, forKey: Keys.crossfadeSeconds)
        }
    }

    /// Smart Automix: monitors outro energy to start dual-player overlap early without quiet gaps.
    var automixEnabled: Bool {
        didSet {
            UserDefaults.standard.set(automixEnabled, forKey: Keys.automixEnabled)
        }
    }

    var normalizeVolume: Bool {
        didSet {
            UserDefaults.standard.set(normalizeVolume, forKey: Keys.normalizeVolume)
        }
    }

    var skipSilenceEnabled: Bool {
        didSet {
            UserDefaults.standard.set(skipSilenceEnabled, forKey: Keys.skipSilenceEnabled)
        }
    }

    /// Global base correction in milliseconds (default +180 ms), configurable by user.
    var lyricsBaseCorrectionMs: Double {
        didSet {
            UserDefaults.standard.set(lyricsBaseCorrectionMs, forKey: Keys.lyricsBaseCorrectionMs)
        }
    }

    /// Target language code for lyrics translation ("" = Off).
    var lyricsTranslationLanguage: String {
        didSet {
            UserDefaults.standard.set(lyricsTranslationLanguage, forKey: Keys.lyricsTranslationLanguage)
        }
    }

    /// Show transliterated Latin romanization under non-Latin lyrics.
    var lyricsRomanizeEnabled: Bool {
        didSet {
            UserDefaults.standard.set(lyricsRomanizeEnabled, forKey: Keys.lyricsRomanizeEnabled)
        }
    }

    /// Per-track lyrics timing offsets in milliseconds.
    var lyricsOffsetsMs: [String: Double] {
        didSet {
            UserDefaults.standard.set(lyricsOffsetsMs, forKey: Keys.lyricsOffsetsMs)
        }
    }

    var hasCompletedOnboarding: Bool {
        didSet {
            UserDefaults.standard.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding)
        }
    }

    var userDisplayName: String {
        didSet {
            UserDefaults.standard.set(userDisplayName, forKey: Keys.userDisplayName)
        }
    }

    var accentTheme: AccentTheme {
        didSet {
            UserDefaults.standard.set(accentTheme.rawValue, forKey: Keys.accentTheme)
        }
    }

    var surfaceStyle: AppSurfaceStyle {
        didSet {
            UserDefaults.standard.set(surfaceStyle.rawValue, forKey: Keys.surfaceStyle)
        }
    }

    var artworkThemingEnabled: Bool {
        didSet {
            UserDefaults.standard.set(artworkThemingEnabled, forKey: Keys.artworkThemingEnabled)
        }
    }

    var hapticsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(hapticsEnabled, forKey: Keys.hapticsEnabled)
        }
    }

    var lyricsWordByWord: Bool {
        didSet {
            UserDefaults.standard.set(lyricsWordByWord, forKey: Keys.lyricsWordByWord)
        }
    }

    var lastPlaybackTrackKey: String
    var lastPlaybackTime: TimeInterval
    var customVideoIDs: [String: String] {
        didSet {
            UserDefaults.standard.set(customVideoIDs, forKey: Keys.customVideoIDs)
        }
    }

    var userAvatarData: Data? {
        didSet {
            UserDefaults.standard.set(userAvatarData, forKey: Keys.userAvatarData)
        }
    }

    func customVideoID(for track: Track) -> String? {
        customVideoIDs[trackOffsetKey(for: track)]
    }

    func setCustomVideoID(_ videoID: String?, for track: Track) {
        let key = trackOffsetKey(for: track)
        if let videoID, !videoID.isEmpty {
            customVideoIDs[key] = videoID
        } else {
            customVideoIDs.removeValue(forKey: key)
        }
    }

    func playbackKey(for track: Track) -> String {
        track.videoId ?? track.url.absoluteString
    }

    func savePlaybackPosition(track: Track?, time: TimeInterval) {
        guard let track else { return }
        let key = playbackKey(for: track)
        let clamped = max(0, time)
        lastPlaybackTrackKey = key
        lastPlaybackTime = clamped
        UserDefaults.standard.set(key, forKey: Keys.lastPlaybackTrackKey)
        UserDefaults.standard.set(clamped, forKey: Keys.lastPlaybackTime)
    }

    func savedPlaybackTime(for track: Track) -> TimeInterval {
        let key = playbackKey(for: track)
        guard lastPlaybackTrackKey == key else { return 0 }
        return max(0, lastPlaybackTime)
    }

    enum AudioSourceKind: String, Sendable {
        case local = "Local File"
        case youtube = "YouTube"
        case jiosaavn = "JioSaavn"

        static func detect(from track: Track?) -> AudioSourceKind {
            guard let track else { return .youtube }
            if !track.isOnline { return .local }
            let urlStr = track.url.absoluteString.lowercased()
            if urlStr.contains("saavn") || urlStr.contains("jiosaavn") || (track.videoId ?? "").hasPrefix("saavn_") {
                return .jiosaavn
            }
            return .youtube
        }
    }

    func effectiveLyricsOffsetMs(for track: Track?) -> Double {
        let trackOffset = track.map { lyricsOffsetMs(for: $0) } ?? 0
        return lyricsBaseCorrectionMs + trackOffset
    }

    func lyricsOffsetMs(for track: Track) -> Double {
        lyricsOffsetsMs[trackOffsetKey(for: track)] ?? 0
    }

    func setLyricsOffsetMs(_ ms: Double, for track: Track) {
        let key = trackOffsetKey(for: track)
        let clamped = max(-10000, min(10000, ms))
        if abs(clamped) < 1 {
            lyricsOffsetsMs.removeValue(forKey: key)
        } else {
            lyricsOffsetsMs[key] = clamped
        }
    }

    private func trackOffsetKey(for track: Track) -> String {
        "\(track.title.lowercased())::\(track.artist.lowercased())"
    }

    private init() {
        if UserDefaults.standard.object(forKey: Keys.lyricsAutoScroll) != nil {
            self.lyricsAutoScroll = UserDefaults.standard.bool(forKey: Keys.lyricsAutoScroll)
        } else {
            self.lyricsAutoScroll = true
        }

        if let raw = UserDefaults.standard.string(forKey: Keys.lyricsFontSize),
           let scale = LyricsFontScale(rawValue: raw) {
            self.lyricsFontSize = scale
        } else {
            self.lyricsFontSize = .standard
        }

        if let rawQ = UserDefaults.standard.string(forKey: Keys.preferredVideoQuality),
           let q = VideoQualityPreference(rawValue: rawQ) {
            self.preferredVideoQuality = q
        } else {
            self.preferredVideoQuality = .p1080
        }

        if UserDefaults.standard.object(forKey: Keys.animatedCanvasEnabled) != nil {
            self.animatedCanvasEnabled = UserDefaults.standard.bool(forKey: Keys.animatedCanvasEnabled)
        } else {
            self.animatedCanvasEnabled = true
        }

        if UserDefaults.standard.object(forKey: Keys.crossfadeSeconds) != nil {
            self.crossfadeSeconds = max(0, min(12, UserDefaults.standard.double(forKey: Keys.crossfadeSeconds)))
        } else {
            self.crossfadeSeconds = 3.0
        }
        self.automixEnabled = UserDefaults.standard.bool(forKey: Keys.automixEnabled)
        if UserDefaults.standard.object(forKey: Keys.normalizeVolume) != nil {
            self.normalizeVolume = UserDefaults.standard.bool(forKey: Keys.normalizeVolume)
        } else {
            self.normalizeVolume = true
        }
        self.skipSilenceEnabled = UserDefaults.standard.bool(forKey: Keys.skipSilenceEnabled)

        if UserDefaults.standard.object(forKey: Keys.lyricsBaseCorrectionMs) != nil {
            self.lyricsBaseCorrectionMs = UserDefaults.standard.double(forKey: Keys.lyricsBaseCorrectionMs)
        } else {
            self.lyricsBaseCorrectionMs = 180
        }
        self.lyricsTranslationLanguage = UserDefaults.standard.string(forKey: Keys.lyricsTranslationLanguage) ?? ""
        if UserDefaults.standard.object(forKey: Keys.lyricsRomanizeEnabled) != nil {
            self.lyricsRomanizeEnabled = UserDefaults.standard.bool(forKey: Keys.lyricsRomanizeEnabled)
        } else {
            self.lyricsRomanizeEnabled = true
        }

        if let savedOffsets = UserDefaults.standard.dictionary(forKey: Keys.lyricsOffsetsMs) as? [String: Double] {
            self.lyricsOffsetsMs = savedOffsets
        } else {
            self.lyricsOffsetsMs = [:]
        }

        self.hasCompletedOnboarding = UserDefaults.standard.bool(forKey: Keys.hasCompletedOnboarding)
        self.userDisplayName = UserDefaults.standard.string(forKey: Keys.userDisplayName) ?? ""

        if let rawTheme = UserDefaults.standard.string(forKey: Keys.accentTheme),
           let theme = AccentTheme(rawValue: rawTheme) {
            self.accentTheme = theme
        } else {
            self.accentTheme = .electricViolet
        }

        if let rawSurface = UserDefaults.standard.string(forKey: Keys.surfaceStyle),
           let surface = AppSurfaceStyle(rawValue: rawSurface) {
            self.surfaceStyle = surface
        } else {
            self.surfaceStyle = .system
        }

        if UserDefaults.standard.object(forKey: Keys.lyricsWordByWord) != nil {
            self.lyricsWordByWord = UserDefaults.standard.bool(forKey: Keys.lyricsWordByWord)
        } else {
            self.lyricsWordByWord = true
        }

        self.lastPlaybackTrackKey = UserDefaults.standard.string(forKey: Keys.lastPlaybackTrackKey) ?? ""
        self.lastPlaybackTime = UserDefaults.standard.double(forKey: Keys.lastPlaybackTime)
        self.customVideoIDs = UserDefaults.standard.dictionary(forKey: Keys.customVideoIDs) as? [String: String] ?? [:]
        self.userAvatarData = UserDefaults.standard.data(forKey: Keys.userAvatarData)
        self.wavySeekBarEnabled = UserDefaults.standard.bool(forKey: Keys.wavySeekBarEnabled)
        if UserDefaults.standard.object(forKey: Keys.artworkThemingEnabled) != nil {
            self.artworkThemingEnabled = UserDefaults.standard.bool(forKey: Keys.artworkThemingEnabled)
        } else {
            self.artworkThemingEnabled = true
        }
        if UserDefaults.standard.object(forKey: Keys.hapticsEnabled) != nil {
            self.hapticsEnabled = UserDefaults.standard.bool(forKey: Keys.hapticsEnabled)
        } else {
            self.hapticsEnabled = true
        }
    }
}
