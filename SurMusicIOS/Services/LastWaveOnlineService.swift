import Foundation
import CryptoKit

/// Online music search and stream resolution powered by LastWave-Desktop's InnerTube architecture.
actor LastWaveOnlineService {
    static let shared = LastWaveOnlineService()

    private static let musicApi = "https://music.youtube.com/youtubei/v1"
    private static let youtubeApi = "https://www.youtube.com/youtubei/v1"
    private static let musicOrigin = "https://music.youtube.com"
    private static let webUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"
    private static let fallbackWebKey = "AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30"
    private static let fallbackWebVersion = "1.20260707.12.00"
    private static let songsSearchFilter = "EgWKAQIIAWoKEAkQBRAKEAMQBA=="
    private static let artistSearchFilter = "EgWKAQIgAWoKEAkQBRAKEAMQBA=="
    private static let albumSearchFilter = "EgWKAQIYAWoKEAkQBRAKEAMQBA=="
    private static let videosSearchFilter = "EgWKAQIQAWoKEAkQBRAKEAMQBA=="
    private static let playlistsSearchFilter = "EgWKAQIoAWoKEAkQBRAKEAMQBA=="

    struct OnlineArtist: Identifiable, Codable, Hashable, Sendable {
        let id: String
        let name: String
        let subtitle: String
        let artworkURL: URL?
    }

    struct OnlineAlbum: Identifiable, Hashable, Sendable {
        let id: String
        let title: String
        let subtitle: String
        let artworkURL: URL?
    }

    struct OnlinePlaylist: Identifiable, Hashable, Sendable {
        let id: String
        let title: String
        let subtitle: String
        let artworkURL: URL?
    }

    struct ArtistAboutInfo: Codable, Hashable, Sendable {
        let bio: String?
        let sourceName: String?
        let sourceURL: URL?
        let imageURL: URL?
        let subscriberCount: String?
        let origin: String?
        let genres: [String]
        let activeYears: String?
        let artistType: String?
    }

    struct ArtistPageData: Sendable {
        let topSongs: [Track]
        let albums: [OnlineAlbum]
        let relatedArtists: [OnlineArtist]
        let about: ArtistAboutInfo?
    }

    struct UnifiedSearchResults: Sendable {
        let artists: [OnlineArtist]
        let songs: [Track]
    }

    private struct PlayerClient {
        let name: String
        let clientId: String
        let version: String
        let apiKey: String
        let userAgent: String
        let osName: String?
        let osVersion: String?
        let deviceMake: String?
        let deviceModel: String?
        let androidSdkVersion: Int?
        var requiresLogin: Bool = false
        var supportsAuthenticated: Bool = false
    }

    private static let directClients: [PlayerClient] = [
        PlayerClient(
            name: "VISIONOS",
            clientId: "101",
            version: "0.1",
            apiKey: "AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc",
            userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            osName: "visionOS",
            osVersion: "1.3.21O771",
            deviceMake: "Apple",
            deviceModel: "RealityDevice14,1",
            androidSdkVersion: nil
        ),
        PlayerClient(
            name: "IOS",
            clientId: "5",
            version: "21.26.4",
            apiKey: "AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc",
            userAgent: "com.google.ios.youtube/21.26.4 (iPhone16,2; U; CPU iOS 18_3_2;)",
            osName: "iPhone",
            osVersion: "18.3.2.22D82",
            deviceMake: "Apple",
            deviceModel: "iPhone16,2",
            androidSdkVersion: nil
        ),
        PlayerClient(
            name: "IOS_MUSIC",
            clientId: "26",
            version: "7.27.0",
            apiKey: "AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc",
            userAgent: "com.google.ios.youtubemusic/7.27.0 (iPhone16,2; U; CPU iOS 17_5_1 like Mac OS X;)",
            osName: "iOS",
            osVersion: "17.5.1.21F90",
            deviceMake: "Apple",
            deviceModel: "iPhone16,2",
            androidSdkVersion: nil
        ),
        PlayerClient(
            name: "ANDROID_VR",
            clientId: "28",
            version: "1.57.29",
            apiKey: "AIzaSyA8eiZmM1FaDVjRy-df2KTyQ_vz_yYM39w",
            userAgent: "com.google.android.apps.youtube.vr.oculus/1.57.29 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
            osName: "Android",
            osVersion: "12L",
            deviceMake: "Oculus",
            deviceModel: "Quest 3",
            androidSdkVersion: 32
        ),
        PlayerClient(
            name: "ANDROID_MUSIC",
            clientId: "21",
            version: "7.27.52",
            apiKey: "AIzaSyA8eiZmM1FaDVjRy-df2KTyQ_vz_yYM39w",
            userAgent: "com.google.android.apps.youtube.music/7.27.52 (Linux; U; Android 14; en_US; Pixel 8; Build/UD1A.230803.041) gzip",
            osName: "Android",
            osVersion: "14",
            deviceMake: "Google",
            deviceModel: "Pixel 8",
            androidSdkVersion: 34
        ),
        PlayerClient(
            name: "ANDROID",
            clientId: "3",
            version: "21.26.364",
            apiKey: "AIzaSyA8eiZmM1FaDVjRy-df2KTyQ_vz_yYM39w",
            userAgent: "com.google.android.youtube/21.26.364 (Linux; U; Android 11) gzip",
            osName: "Android",
            osVersion: "11",
            deviceMake: nil,
            deviceModel: nil,
            androidSdkVersion: nil
        ),
        PlayerClient(
            name: "WEB_REMIX",
            clientId: "67",
            version: "1.20260707.12.00",
            apiKey: fallbackWebKey,
            userAgent: webUserAgent,
            osName: nil,
            osVersion: nil,
            deviceMake: nil,
            deviceModel: nil,
            androidSdkVersion: nil,
            requiresLogin: true,
            supportsAuthenticated: true
        )
    ]

    private var webApiKey: String = fallbackWebKey
    private var webClientVersion: String = fallbackWebVersion
    private var visitorData: String?
    private var preferredClientIndex: Int = 0
    private var inflightStreamTasks: [String: Task<(url: URL, headers: [String: String]), Error>] = [:]
    private var clientCooldownUntil: [String: Date] = [:]
    private var videoClientCooldownUntil: [String: Date] = [:]
    private var authCookie: String?
    private var authSapisid: String?

    var isYouTubeSignedIn: Bool {
        !(authCookie ?? "").isEmpty && !(authSapisid ?? "").isEmpty
    }

    func updateYouTubeAuth(cookie: String?, sapisid: String?) {
        let changed = (authCookie != cookie) || (authSapisid != sapisid)
        authCookie = cookie
        authSapisid = sapisid
        if changed {
            streamCache.removeAll()
            videoClientCooldownUntil.removeAll()
            clientCooldownUntil.removeAll()
        }
    }

    private let apiSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 12
        config.timeoutIntervalForRequest = 10
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()
    private var configFetched = false
    private var lastConfigBootstrapAt: Date?
    private let configBootstrapCooldown: TimeInterval = 45

    private struct CachedStream {
        let url: URL
        let headers: [String: String]
        let expiresAt: Date
    }
    private var streamCache: [String: CachedStream] = [:]
    private var artistSearchCache: [String: [OnlineArtist]] = [:]
    private var moodTracksCache: [String: [Track]] = [:]

    enum OnlineError: LocalizedError {
        case invalidURL
        case networkError(String)
        case httpError(Int, String)
        case unplayable(String, status: String? = nil)
        case noStreamFound
        case classifiedFailure(PlaybackFailureKind, String)

        var httpStatus: Int? {
            if case .httpError(let code, _) = self { return code }
            return nil
        }

        var failureKind: PlaybackFailureKind {
            switch self {
            case .classifiedFailure(let kind, _): return kind
            case .httpError(let code, let msg):
                return PlaybackFailureKind.classify(reason: msg, httpStatus: code)
            case .unplayable(let reason, let status):
                return PlaybackFailureKind.classify(status: status, reason: reason)
            case .noStreamFound:
                return .noStream
            case .networkError(let msg):
                return PlaybackFailureKind.classify(reason: msg)
            case .invalidURL:
                return .unknown
            }
        }

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Invalid online track URL."
            case .networkError(let msg): return msg
            case .httpError(let code, let msg): return "InnerTube HTTP \(code): \(msg)"
            case .unplayable(let reason, _): return reason
            case .noStreamFound: return "No playable audio stream was returned for this track."
            case .classifiedFailure(_, let detail): return detail
            }
        }
    }

    // MARK: - Config

    private func ensureConfig(force: Bool = false) async {
        let now = Date()
        if !force && configFetched && visitorData != nil {
            return
        }
        if let last = lastConfigBootstrapAt, now.timeIntervalSince(last) < configBootstrapCooldown {
            if visitorData != nil || !force {
                return
            }
        }
        lastConfigBootstrapAt = now
        configFetched = true

        guard let url = URL(string: Self.musicOrigin) else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue(Self.webUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        if let (data, _) = try? await apiSession.data(for: req),
           let html = String(data: data, encoding: .utf8) {
            if let key = Self.extractRegex(#""INNERTUBE_API_KEY"\s*:\s*"([^"]+)""#, in: html) {
                webApiKey = key
            }
            if let ver = Self.extractRegex(#""INNERTUBE_CLIENT_VERSION"\s*:\s*"([^"]+)""#, in: html) {
                webClientVersion = ver
            }
            if let vd = Self.extractRegex(#""VISITOR_DATA"\s*:\s*"([^"]+)""#, in: html) {
                visitorData = vd
            }
        }

        // Secondary visitorData bootstrap from sw.js_data if HTML didn't expose VISITOR_DATA
        if visitorData == nil || (visitorData ?? "").isEmpty,
           let swURL = URL(string: "\(Self.musicOrigin)/sw.js_data") {
            var swReq = URLRequest(url: swURL)
            swReq.timeoutInterval = 8
            swReq.setValue(Self.webUserAgent, forHTTPHeaderField: "User-Agent")
            if let (data, _) = try? await apiSession.data(for: swReq),
               let text = String(data: data, encoding: .utf8),
               let vd = Self.extractRegex(#""(Cg[A-Za-z0-9%_\-+=]{16,})""#, in: text) {
                visitorData = vd
            }
        }
    }

    // MARK: - Search & Browse

    func fetchSearchSuggestions(query: String) async -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        await ensureConfig()

        let body: [String: Any] = [
            "context": webContext(),
            "input": trimmed
        ]
        let endpoint = "\(Self.musicApi)/music/get_search_suggestions?key=\(webApiKey)&prettyPrint=false"
        guard let root = try? await postJSON(
            endpoint: endpoint,
            body: body,
            clientName: "WEB_REMIX",
            clientId: "67",
            clientVersion: webClientVersion,
            userAgent: Self.webUserAgent
        ) else {
            return []
        }

        var results: [String] = []
        var seen = Set<String>()
        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let renderer = dict["searchSuggestionRenderer"] as? [String: Any],
                   let suggestion = renderer["suggestion"] as? [String: Any],
                   let runs = suggestion["runs"] as? [[String: Any]] {
                    let text = runs.compactMap { $0["text"] as? String }.joined()
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty, seen.insert(text.lowercased()).inserted {
                        results.append(text)
                    }
                }
                for val in dict.values { walk(val) }
            } else if let arr = node as? [Any] {
                for item in arr { walk(item) }
            }
        }
        walk(root)
        return Array(results.prefix(8))
    }

    func searchSongs(query: String, limit: Int = 30) async throws -> [Track] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        // Direct CID / YouTube Video ID or URL lookup
        if let directVideoId = Self.extractVideoId(from: trimmed) {
            if let track = try? await fetchTrackDetails(videoId: directVideoId) {
                return [track]
            }
        }

        await ensureConfig()

        var body: [String: Any] = [
            "context": webContext(),
            "query": trimmed,
            "params": Self.songsSearchFilter
        ]

        let endpoint = "\(Self.musicApi)/search?key=\(webApiKey)&prettyPrint=false"
        let root = try await postJSON(
            endpoint: endpoint,
            body: body,
            clientName: "WEB_REMIX",
            clientId: "67",
            clientVersion: webClientVersion,
            userAgent: Self.webUserAgent
        )

        var tracks = Self.parseSongRenderers(from: root)
        if tracks.isEmpty {
            // Fallback to unfiltered YouTube Music search (covers uploads/videos)
            body.removeValue(forKey: "params")
            let fallbackRoot = try await postJSON(
                endpoint: endpoint,
                body: body,
                clientName: "WEB_REMIX",
                clientId: "67",
                clientVersion: webClientVersion,
                userAgent: Self.webUserAgent
            )
            tracks = Self.parseSongRenderers(from: fallbackRoot)
        }

        return Array(tracks.prefix(limit))
    }

    func searchArtists(query: String, limit: Int = 12) async throws -> [OnlineArtist] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let cacheKey = trimmed.lowercased()
        if let cached = artistSearchCache[cacheKey], cached.count >= limit || !cached.isEmpty {
            return Array(cached.prefix(limit))
        }
        await ensureConfig()

        let endpoint = "\(Self.musicApi)/search?key=\(webApiKey)&prettyPrint=false"
        let body: [String: Any] = [
            "context": webContext(),
            "query": trimmed,
            "params": Self.artistSearchFilter
        ]

        let root = try await postJSON(
            endpoint: endpoint,
            body: body,
            clientName: "WEB_REMIX",
            clientId: "67",
            clientVersion: webClientVersion,
            userAgent: Self.webUserAgent
        )
        let parsed = Self.parseArtistRenderers(from: root)
        if !parsed.isEmpty {
            artistSearchCache[cacheKey] = parsed
        }
        return Array(parsed.prefix(limit))
    }

    func searchAll(query: String) async throws -> UnifiedSearchResults {
        async let artistsTask = searchArtists(query: query, limit: 12)
        async let songsTask = searchSongs(query: query, limit: 30)

        let artists = (try? await artistsTask) ?? []
        let songs = try await songsTask
        return UnifiedSearchResults(artists: artists, songs: songs)
    }

    func fetchArtistTopSongs(artist: OnlineArtist) async -> [Track] {
        let page = await fetchArtistPage(artist: artist)
        return page.topSongs
    }

    func searchAlbums(query: String, limit: Int = 12) async -> [OnlineAlbum] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        await ensureConfig()

        let endpoint = "\(Self.musicApi)/search?key=\(webApiKey)&prettyPrint=false"
        let body: [String: Any] = [
            "context": webContext(),
            "query": trimmed,
            "params": Self.albumSearchFilter
        ]

        guard let root = try? await postJSON(
            endpoint: endpoint,
            body: body,
            clientName: "WEB_REMIX",
            clientId: "67",
            clientVersion: webClientVersion,
            userAgent: Self.webUserAgent
        ) else {
            return []
        }
        return Array(Self.parseTwoRowAlbums(from: root).prefix(limit))
    }

    func searchVideos(query: String, limit: Int = 15) async -> [Track] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        await ensureConfig()

        let endpoint = "\(Self.musicApi)/search?key=\(webApiKey)&prettyPrint=false"
        let body: [String: Any] = [
            "context": webContext(),
            "query": trimmed,
            "params": Self.videosSearchFilter
        ]

        guard let root = try? await postJSON(
            endpoint: endpoint,
            body: body,
            clientName: "WEB_REMIX",
            clientId: "67",
            clientVersion: webClientVersion,
            userAgent: Self.webUserAgent
        ) else {
            return []
        }
        return Array(Self.parseSongRenderers(from: root).prefix(limit))
    }

    func searchPlaylists(query: String, limit: Int = 12) async -> [OnlinePlaylist] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        await ensureConfig()

        let endpoint = "\(Self.musicApi)/search?key=\(webApiKey)&prettyPrint=false"
        let body: [String: Any] = [
            "context": webContext(),
            "query": trimmed,
            "params": Self.playlistsSearchFilter
        ]

        guard let root = try? await postJSON(
            endpoint: endpoint,
            body: body,
            clientName: "WEB_REMIX",
            clientId: "67",
            clientVersion: webClientVersion,
            userAgent: Self.webUserAgent
        ) else {
            return []
        }
        return Array(Self.parsePlaylistRenderers(from: root).prefix(limit))
    }

    func fetchPlaylistTracks(playlistId: String) async -> [Track] {
        await ensureConfig()
        let browseId = playlistId.hasPrefix("VL") ? playlistId : "VL\(playlistId)"
        let endpoint = "\(Self.musicApi)/browse?key=\(webApiKey)&prettyPrint=false"
        let body: [String: Any] = [
            "context": webContext(),
            "browseId": browseId
        ]
        guard let root = try? await postJSON(
            endpoint: endpoint,
            body: body,
            clientName: "WEB_REMIX",
            clientId: "67",
            clientVersion: webClientVersion,
            userAgent: Self.webUserAgent
        ) else {
            return []
        }
        return Self.parseSongRenderers(from: root)
    }

    private static func parsePlaylistRenderers(from root: Any) -> [OnlinePlaylist] {
        var results: [OnlinePlaylist] = []
        var seenIds = Set<String>()
        collectPlaylistRenderers(from: root, into: &results, seen: &seenIds)
        return results
    }

    private static func collectPlaylistRenderers(from node: Any, into results: inout [OnlinePlaylist], seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let renderer = dict["musicResponsiveListItemRenderer"] as? [String: Any],
               let nav = renderer["navigationEndpoint"] as? [String: Any],
               let browse = nav["browseEndpoint"] as? [String: Any],
               let browseId = browse["browseId"] as? String,
               browseId.hasPrefix("VL") || browseId.hasPrefix("PL") || browseId.hasPrefix("RDCLAK") {
                if !seen.contains(browseId) {
                    let cols = (renderer["flexColumns"] as? [[String: Any]]) ?? []
                    let title = cols.first.flatMap { extractColumnRuns($0).first } ?? "Playlist"
                    let subtitle = cols.dropFirst().first.map { extractColumnRuns($0).joined(separator: " ") } ?? ""
                    let artURL = extractThumbnailURL(from: renderer["thumbnail"])
                    seen.insert(browseId)
                    results.append(OnlinePlaylist(id: browseId, title: title, subtitle: subtitle, artworkURL: artURL))
                }
            }
            for val in dict.values {
                collectPlaylistRenderers(from: val, into: &results, seen: &seen)
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                collectPlaylistRenderers(from: item, into: &results, seen: &seen)
            }
        }
    }

    enum ArtistResolutionResult: Sendable {
        case resolved(OnlineArtist)
        case ambiguous([OnlineArtist])
        case notFound
    }

    private var verifiedArtistCache: [String: OnlineArtist] = [:]

    nonisolated static func normalizeArtistName(_ raw: String) -> String {
        raw.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    func cacheVerifiedArtistSelection(_ artist: OnlineArtist, for artistName: String) {
        let key = Self.normalizeArtistName(artistName)
        guard !key.isEmpty else { return }
        verifiedArtistCache[key] = artist
    }

    func resolveVerifiedArtist(for track: Track) async -> ArtistResolutionResult {
        let primaryName = track.artists.first?.name ?? track.artist
        let cleanName = primaryName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return .notFound }

        if let directId = track.artistId, directId.hasPrefix("UC") || directId.hasPrefix("MPLA") {
            let direct = OnlineArtist(id: directId, name: cleanName, subtitle: "", artworkURL: track.artworkURL)
            return .resolved(direct)
        }

        let normTarget = Self.normalizeArtistName(cleanName)
        if let cached = verifiedArtistCache[normTarget] {
            return .resolved(cached)
        }

        guard let candidates = try? await searchArtists(query: cleanName, limit: 8), !candidates.isEmpty else {
            return .notFound
        }

        let exactCandidates = candidates.filter {
            Self.normalizeArtistName($0.name) == normTarget
        }

        let normTrackTitle = Self.normalizeArtistName(track.title)
        for candidate in exactCandidates {
            let page = await fetchArtistPage(artist: candidate)
            let verified = page.topSongs.contains { song in
                if let vid = track.videoId, !vid.isEmpty, song.videoId == vid {
                    return true
                }
                return !normTrackTitle.isEmpty && Self.normalizeArtistName(song.title) == normTrackTitle
            }
            if verified {
                verifiedArtistCache[normTarget] = candidate
                return .resolved(candidate)
            }
        }

        return .ambiguous(candidates)
    }

    func fetchArtistPage(artist: OnlineArtist) async -> ArtistPageData {
        await ensureConfig()
        let cleanName = artist.name.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Resolve a valid UC... or MPLA... channel browseId if artist.id isn't one (exact normalised match only)
        var targetBrowseId = (artist.id.hasPrefix("UC") || artist.id.hasPrefix("MPLA")) ? artist.id : nil
        if targetBrowseId == nil, !cleanName.isEmpty {
            let normTarget = Self.normalizeArtistName(cleanName)
            if let cached = verifiedArtistCache[normTarget] {
                targetBrowseId = cached.id
            } else if let matches = try? await searchArtists(query: cleanName, limit: 8) {
                let exact = matches.first {
                    Self.normalizeArtistName($0.name) == normTarget
                }
                targetBrowseId = exact?.id
            }
        }
        let resolvedBrowseId = targetBrowseId ?? artist.id

        let endpoint = "\(Self.musicApi)/browse?key=\(webApiKey)&prettyPrint=false"
        let body: [String: Any] = [
            "context": webContext(),
            "browseId": resolvedBrowseId
        ]

        if !resolvedBrowseId.isEmpty,
           let root = try? await postJSON(
            endpoint: endpoint,
            body: body,
            clientName: "WEB_REMIX",
            clientId: "67",
            clientVersion: webClientVersion,
            userAgent: Self.webUserAgent
           ) {
            let parsedAlbums = Self.parseTwoRowAlbums(from: root)
            let parsedRelated = Self.parseTwoRowArtists(from: root, excludingId: resolvedBrowseId)
            let parsedAbout = Self.parseArtistHeaderAbout(from: root, artistName: cleanName)

            // Find the Songs shelf specifically & follow its "Show all" browseEndpoint (like LastWave-native)
            var shelfSongs: [Track] = []
            var moreBrowseId: String?
            var moreParams: String?

            var shelves: [[String: Any]] = []
            Self.collectDicts(in: root, key: "musicShelfRenderer", into: &shelves)
            Self.collectDicts(in: root, key: "musicCarouselShelfRenderer", into: &shelves)

            for shelf in shelves {
                let heading = Self.extractShelfHeading(from: shelf).lowercased()
                if heading.contains("song") || heading.contains("track") {
                    shelfSongs = Self.parseSongRenderers(from: shelf)
                    if let endpointDict = Self.extractMoreBrowseEndpoint(from: shelf) {
                        moreBrowseId = endpointDict["browseId"] as? String
                        moreParams = endpointDict["params"] as? String
                    }
                    break
                }
            }

            // Follow the "Show all" endpoint to load the full song catalog instead of the 5-track preview
            if let moreId = moreBrowseId, !moreId.isEmpty {
                var moreBody: [String: Any] = [
                    "context": webContext(),
                    "browseId": moreId
                ]
                if let moreParams, !moreParams.isEmpty {
                    moreBody["params"] = moreParams
                }
                if let moreRoot = try? await postJSON(
                    endpoint: endpoint,
                    body: moreBody,
                    clientName: "WEB_REMIX",
                    clientId: "67",
                    clientVersion: webClientVersion,
                    userAgent: Self.webUserAgent
                ) {
                    let fullSongs = Self.parseSongRenderers(from: moreRoot)
                    if !fullSongs.isEmpty {
                        shelfSongs = fullSongs
                    }
                }
            }

            if shelfSongs.isEmpty {
                shelfSongs = Self.parseSongRenderers(from: root)
            }

            // Normalize "Unknown Artist" entries on the artist's own page
            var finalSongs = shelfSongs.map { track -> Track in
                var copy = track
                if copy.artist == "Unknown Artist" || copy.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    copy.artist = cleanName.isEmpty ? "Unknown Artist" : cleanName
                }
                return copy
            }

            // Only if browse returned zero songs, fall back to strictly filtered artist search
            if finalSongs.isEmpty, !cleanName.isEmpty {
                let searched = (try? await searchSongs(query: cleanName, limit: 30)) ?? []
                finalSongs = searched.filter { track in
                    track.artist.localizedCaseInsensitiveContains(cleanName) ||
                    cleanName.localizedCaseInsensitiveContains(track.artist) ||
                    track.artist == "Unknown Artist"
                }
            }

            let finalAlbums = parsedAlbums.isEmpty
                ? await searchAlbums(query: cleanName, limit: 12)
                : parsedAlbums

            return ArtistPageData(
                topSongs: Array(finalSongs.prefix(100)),
                albums: Array(finalAlbums.prefix(16)),
                relatedArtists: Array(parsedRelated.prefix(12)),
                about: parsedAbout
            )
        }

        // Strict fallback when no browse response was available
        async let songsTask = searchSongs(query: cleanName, limit: 30)
        async let albumsTask = searchAlbums(query: cleanName, limit: 12)
        let searchedSongs = ((try? await songsTask) ?? []).filter { track in
            cleanName.isEmpty ||
            track.artist.localizedCaseInsensitiveContains(cleanName) ||
            cleanName.localizedCaseInsensitiveContains(track.artist) ||
            track.artist == "Unknown Artist"
        }
        return ArtistPageData(
            topSongs: searchedSongs,
            albums: await albumsTask,
            relatedArtists: [],
            about: nil
        )
    }

    private static func parseArtistHeaderAbout(from root: [String: Any], artistName: String) -> ArtistAboutInfo? {
        let header = root["header"] as? [String: Any]
        let immersive = header?["musicImmersiveHeaderRenderer"] as? [String: Any]
        let visual = header?["musicVisualHeaderRenderer"] as? [String: Any]
        let detail = header?["musicDetailHeaderRenderer"] as? [String: Any]
        let renderer = immersive ?? visual ?? detail

        let descRuns = (renderer?["description"] as? [String: Any])?["runs"] as? [[String: Any]]
        let rawDesc = descRuns?.compactMap { $0["text"] as? String }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let bio = (rawDesc?.isEmpty == false) ? rawDesc : nil

        let subRenderer = (renderer?["subscriptionButton"] as? [String: Any])?["subscribeButtonRenderer"] as? [String: Any]
        let subTextRuns = (subRenderer?["longSubscriberCountText"] as? [String: Any])?["runs"] as? [[String: Any]]
            ?? (subRenderer?["subscriberCountText"] as? [String: Any])?["runs"] as? [[String: Any]]
        let rawSubs = subTextRuns?.compactMap { $0["text"] as? String }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let subscribers = (rawSubs?.isEmpty == false) ? rawSubs : nil

        var headerImageURL: URL?
        if let thumb = renderer?["thumbnail"] as? [String: Any],
           let mThumb = thumb["musicThumbnailRenderer"] as? [String: Any],
           let tContainer = mThumb["thumbnail"] as? [String: Any],
           let thumbs = tContainer["thumbnails"] as? [[String: Any]],
           let urlStr = thumbs.last?["url"] as? String {
            headerImageURL = URL(string: urlStr)
        }

        let genreRuns = (renderer?["genre"] as? [String: Any])?["runs"] as? [[String: Any]]
        let genreText = genreRuns?.compactMap { $0["text"] as? String }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let genres = (genreText?.isEmpty == false) ? [genreText!] : []

        #if DEBUG
        print("[ArtistBrowse] '\(artistName)' header keys=\(Array((renderer ?? [:]).keys).sorted()) | description=\(bio != nil) | subscribers=\(subscribers ?? "nil") | headerImage=\(headerImageURL != nil) | genre=\(genres.first ?? "nil")")
        #endif

        guard bio != nil || subscribers != nil || headerImageURL != nil || !genres.isEmpty else {
            return nil
        }

        return ArtistAboutInfo(
            bio: bio,
            sourceName: bio != nil ? "YouTube Music" : nil,
            sourceURL: nil,
            imageURL: headerImageURL,
            subscriberCount: subscribers,
            origin: nil,
            genres: genres,
            activeYears: nil,
            artistType: nil
        )
    }

    private static func extractShelfHeading(from shelf: [String: Any]) -> String {
        if let runs = (shelf["title"] as? [String: Any])?["runs"] as? [[String: Any]] {
            return runs.compactMap { $0["text"] as? String }.joined()
        }
        if let header = shelf["header"] as? [String: Any],
           let basic = header["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any],
           let runs = (basic["title"] as? [String: Any])?["runs"] as? [[String: Any]] {
            return runs.compactMap { $0["text"] as? String }.joined()
        }
        return ""
    }

    private static func extractMoreBrowseEndpoint(from shelf: [String: Any]) -> [String: Any]? {
        if let ep = (shelf["bottomEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any] {
            return ep
        }
        if let runs = (shelf["bottomText"] as? [String: Any])?["runs"] as? [[String: Any]],
           let nav = runs.first?["navigationEndpoint"] as? [String: Any],
           let ep = nav["browseEndpoint"] as? [String: Any] {
            return ep
        }
        if let runs = (shelf["title"] as? [String: Any])?["runs"] as? [[String: Any]],
           let nav = runs.first?["navigationEndpoint"] as? [String: Any],
           let ep = nav["browseEndpoint"] as? [String: Any] {
            return ep
        }
        if let header = shelf["header"] as? [String: Any],
           let basic = header["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any],
           let moreBtn = basic["moreContentButton"] as? [String: Any],
           let btn = moreBtn["buttonRenderer"] as? [String: Any],
           let nav = btn["navigationEndpoint"] as? [String: Any],
           let ep = nav["browseEndpoint"] as? [String: Any] {
            return ep
        }
        return nil
    }

    private static func collectDicts(in node: Any, key: String, into results: inout [[String: Any]]) {
        if let dict = node as? [String: Any] {
            if let match = dict[key] as? [String: Any] {
                results.append(match)
            }
            for value in dict.values {
                collectDicts(in: value, key: key, into: &results)
            }
        } else if let array = node as? [Any] {
            for item in array {
                collectDicts(in: item, key: key, into: &results)
            }
        }
    }

    func fetchAlbumTracks(album: OnlineAlbum, artistName: String) async -> [Track] {
        await ensureConfig()
        let endpoint = "\(Self.musicApi)/browse?key=\(webApiKey)&prettyPrint=false"
        let body: [String: Any] = [
            "context": webContext(),
            "browseId": album.id
        ]

        if let root = try? await postJSON(
            endpoint: endpoint,
            body: body,
            clientName: "WEB_REMIX",
            clientId: "67",
            clientVersion: webClientVersion,
            userAgent: Self.webUserAgent
        ) {
            let tracks = Self.parseSongRenderers(from: root)
            if !tracks.isEmpty {
                return tracks.map { t in
                    var copy = t
                    if copy.album == "Sur Music" { copy.album = album.title }
                    if copy.artist == "Unknown Artist" { copy.artist = artistName }
                    if copy.artworkURL == nil { copy.artworkURL = album.artworkURL }
                    return copy
                }
            }
        }

        return (try? await searchSongs(query: "\(artistName) \(album.title)", limit: 15)) ?? []
    }

    struct HomeSections: Codable, Sendable {
        let topPicks: [Track]
        let trending: [Track]
        let chill: [Track]
        let popHits: [Track]
    }

    func fetchHomeSections() async throws -> HomeSections {
        async let homeTask = fetchBrowseTracks(browseId: "FEmusic_home")
        async let chartsTask = fetchBrowseTracks(browseId: "FEmusic_charts")
        async let chillTask = searchSongs(query: "chill lofi beats aesthetic", limit: 12)

        let homeTracks = (try? await homeTask) ?? []
        let charts = (try? await chartsTask) ?? []
        let chill = (try? await chillTask) ?? []

        let topPicks = homeTracks.isEmpty
            ? (charts.isEmpty ? ((try? await searchSongs(query: "top hits 2026", limit: 14)) ?? []) : Array(charts.prefix(14)))
            : Array(homeTracks.prefix(16))

        let trending = charts.isEmpty ? homeTracks : charts

        if topPicks.isEmpty && trending.isEmpty && chill.isEmpty {
            throw OnlineError.networkError("Unable to reach Sur Music online catalog.")
        }

        return HomeSections(
            topPicks: topPicks,
            trending: trending.isEmpty ? topPicks : trending,
            chill: chill,
            popHits: homeTracks.count > 16 ? Array(homeTracks.dropFirst(16).prefix(14)) : []
        )
    }

    func fetchMoodTracks(mood: String) async -> [Track] {
        let key = mood.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let cached = moodTracksCache[key], !cached.isEmpty {
            return cached
        }
        let query: String
        switch key {
        case "energize": query = "energetic upbeat pop dance hits"
        case "relax": query = "chill acoustic ambient relax music"
        case "workout": query = "workout gym motivation hip hop edm"
        case "focus": query = "deep focus instrumental lofi study"
        case "feel good": query = "feel good happy indie pop songs"
        case "party": query = "party club dance hits 2026"
        case "commute": query = "driving road trip hits playlist"
        default: query = "\(mood) music hits"
        }
        let tracks = (try? await searchSongs(query: query, limit: 18)) ?? []
        if !tracks.isEmpty {
            moodTracksCache[key] = tracks
        }
        return tracks
    }

    func fetchBrowseTracks(browseId: String = "FEmusic_charts") async throws -> [Track] {
        await ensureConfig()
        let endpoint = "\(Self.musicApi)/browse?key=\(webApiKey)&prettyPrint=false"
        let body: [String: Any] = [
            "context": webContext(),
            "browseId": browseId
        ]
        let root = try await postJSON(
            endpoint: endpoint,
            body: body,
            clientName: "WEB_REMIX",
            clientId: "67",
            clientVersion: webClientVersion,
            userAgent: Self.webUserAgent
        )
        return Array(Self.parseSongRenderers(from: root).prefix(40))
    }

    /// Normalizes a song title to its core base name (stripping remaster/live/acoustic/official suffixes)
    /// so radio/autoplay doesn't queue duplicate covers or alternate versions of the same song.
    private static func normalizedSongBaseTitle(_ title: String) -> String {
        var s = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        if let regex = try? NSRegularExpression(pattern: "\\s*[\\(\\[].*?[\\)\\]]", options: []) {
            s = regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
        }
        if let dashRange = s.range(of: " - ") {
            let suffix = s[dashRange.upperBound...].lowercased()
            let versionWords = ["remaster", "live", "acoustic", "remix", "cover", "sped up", "slowed", "instrumental", "karaoke", "edit", "version", "radio", "official", "audio", "video", "lyrics"]
            if versionWords.contains(where: { suffix.contains($0) }) {
                s = String(s[..<dashRange.lowerBound])
            }
        }
        if let featRange = s.range(of: " feat", options: .caseInsensitive) ?? s.range(of: " ft.", options: .caseInsensitive) {
            s = String(s[..<featRange.lowerBound])
        }
        let cleaned = s.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
        return String(String.UnicodeScalarView(cleaned))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func filterRadioTracks(_ candidates: [Track], seedVideoId: String, seedTitle: String) -> [Track] {
        let seedBase = normalizedSongBaseTitle(seedTitle)
        var seenVideoIDs: Set<String> = [seedVideoId]
        var seenTitles: Set<String> = seedBase.count >= 3 ? [seedBase] : []
        var filtered: [Track] = []

        for track in candidates {
            guard let vid = track.videoId, !vid.isEmpty, !seenVideoIDs.contains(vid) else { continue }
            let base = normalizedSongBaseTitle(track.title)
            if base.count >= 3 {
                if seenTitles.contains(base) { continue }
                if seedBase.count >= 4 && (base == seedBase || base.hasPrefix(seedBase + " ") || seedBase.hasPrefix(base + " ")) {
                    continue
                }
                seenTitles.insert(base)
            }
            seenVideoIDs.insert(vid)
            filtered.append(track)
        }
        return filtered
    }

    /// Fetches YouTube Music "Up Next / Radio" related songs for Autoplay (matching Spotify / YT Music).
    func fetchRelatedTracks(videoId: String, artist: String, title: String) async -> [Track] {
        await ensureConfig()
        let endpoint = "\(Self.musicApi)/next?key=\(webApiKey)&prettyPrint=false"

        // 1. Primary: YouTube Music Radio (RDAMVM) with `params: wAEB` (matching LastWave-iOS & YT Music)
        // 2. Secondary: Standard YouTube Mix Radio (RD) if RDAMVM returns empty
        for playlistId in ["RDAMVM\(videoId)", "RD\(videoId)"] {
            let body: [String: Any] = [
                "context": webContext(),
                "videoId": videoId,
                "playlistId": playlistId,
                "params": "wAEB",
                "isAudioOnly": true
            ]

            if let root = try? await postJSON(
                endpoint: endpoint,
                body: body,
                clientName: "WEB_REMIX",
                clientId: "67",
                clientVersion: webClientVersion,
                userAgent: Self.webUserAgent
            ) {
                let panelTracks = Self.parsePlaylistPanelRenderers(from: root)
                let cleaned = Self.filterRadioTracks(panelTracks, seedVideoId: videoId, seedTitle: title)
                if !cleaned.isEmpty {
                    return Array(cleaned.prefix(25))
                }
            }
        }

        // 3. Fallback: search similar tracks by artist (filtering out same-title covers/duplicates)
        let query = artist != "Unknown Artist" ? "\(artist) mix songs" : "\(title) similar songs"
        let searched = (try? await searchSongs(query: query, limit: 20)) ?? []
        let cleaned = Self.filterRadioTracks(searched, seedVideoId: videoId, seedTitle: title)
        return Array(cleaned.prefix(15))
    }

    /// Generates "Because You Listened To <Artist>" recommendations from recent listening history.
    func fetchPersonalizedRecommendations(from recentTracks: [Track]) async -> (seedLabel: String, tracks: [Track]) {
        guard let seed = recentTracks.first(where: { $0.isOnline }) ?? recentTracks.first else {
            return ("", [])
        }
        let seedLabel = seed.artist != "Unknown Artist" ? seed.artist : seed.title
        if let videoId = seed.videoId {
            let related = await fetchRelatedTracks(videoId: videoId, artist: seed.artist, title: seed.title)
            return (seedLabel, related)
        } else {
            let searched = (try? await searchSongs(query: "\(seedLabel) songs", limit: 15)) ?? []
            return (seedLabel, searched)
        }
    }

    struct PersonalizedMix: Identifiable, Codable, Sendable {
        let id: String
        let title: String
        let subtitle: String
        let tag: String
        let tracks: [Track]
        let queryFallback: String
    }

    struct PersonalizedHomeFeed: Codable, Sendable {
        let primarySeedLabel: String
        let secondarySeedLabel: String
        let quickPicks: [Track]
        let topPicksForYou: [Track]
        let becauseYouListened: [Track]
        let moreLikeSecondary: [Track]
        let topArtists: [OnlineArtist]
        let mixes: [PersonalizedMix]
        let isPersonalized: Bool
    }

    /// Builds a multi-signal personalized Home feed from the user's recently played songs,
    /// favorited/library tracks, and recent searches.
    func fetchPersonalizedHomeFeed(
        recentTracks: [Track],
        favoriteTracks: [Track],
        recentSearches: [String],
        followedArtists: [OnlineArtist] = []
    ) async -> PersonalizedHomeFeed {
        // Combine recent plays + favorites + followed artists, prioritizing recent plays while preserving unique artists/tracks.
        var combinedSeeds: [Track] = []
        var seenSeedKeys = Set<String>()
        for track in (recentTracks + favoriteTracks) {
            let key = track.videoId ?? "\(track.title.lowercased())|\(track.artist.lowercased())"
            if seenSeedKeys.insert(key).inserted {
                combinedSeeds.append(track)
            }
        }
        for artist in followedArtists {
            let key = "followed::\(artist.name.lowercased())"
            if seenSeedKeys.insert(key).inserted {
                combinedSeeds.append(
                    Track(
                        url: URL(string: "https://music.youtube.com/channel/\(artist.id)") ?? URL(fileURLWithPath: "/"),
                        artworkURL: artist.artworkURL,
                        title: artist.name,
                        artist: artist.name,
                        artistId: artist.id,
                        artists: [TrackArtistRef(name: artist.name, id: artist.id)],
                        album: "",
                        duration: 0
                    )
                )
            }
        }

        guard !combinedSeeds.isEmpty else {
            return PersonalizedHomeFeed(
                primarySeedLabel: "",
                secondarySeedLabel: "",
                quickPicks: [],
                topPicksForYou: [],
                becauseYouListened: [],
                moreLikeSecondary: [],
                topArtists: [],
                mixes: [],
                isPersonalized: false
            )
        }

        // Pick up to 3 distinct artist seeds for rich multi-artist personalization.
        var distinctArtistSeeds: [Track] = []
        var seenArtists = Set<String>()
        for track in combinedSeeds {
            let artistKey = track.artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !artistKey.isEmpty, artistKey != "unknown artist", artistKey != "sur music" else { continue }
            if seenArtists.insert(artistKey).inserted {
                distinctArtistSeeds.append(track)
            }
            if distinctArtistSeeds.count >= 4 { break }
        }
        if distinctArtistSeeds.isEmpty, let first = combinedSeeds.first {
            distinctArtistSeeds = [first]
        }

        let primarySeed = distinctArtistSeeds[0]
        let secondarySeed = distinctArtistSeeds.count > 1 ? distinctArtistSeeds[1] : nil
        let tertiarySeed = distinctArtistSeeds.count > 2 ? distinctArtistSeeds[2] : nil

        let primaryLabel = primarySeed.artist != "Unknown Artist" ? primarySeed.artist : primarySeed.title
        let secondaryLabel = secondarySeed.map { $0.artist != "Unknown Artist" ? $0.artist : $0.title } ?? ""

        // Fan out related-radio & artist lookups concurrently.
        async let primaryRelatedTask: [Track] = {
            if let vid = primarySeed.videoId {
                return await fetchRelatedTracks(videoId: vid, artist: primarySeed.artist, title: primarySeed.title)
            }
            return (try? await searchSongs(query: "\(primaryLabel) hits", limit: 15)) ?? []
        }()

        async let secondaryRelatedTask: [Track] = {
            guard let sec = secondarySeed else { return [] }
            if let vid = sec.videoId {
                return await fetchRelatedTracks(videoId: vid, artist: sec.artist, title: sec.title)
            }
            return (try? await searchSongs(query: "\(secondaryLabel) songs", limit: 12)) ?? []
        }()

        async let tertiaryRelatedTask: [Track] = {
            guard let tert = tertiarySeed else { return [] }
            let label = tert.artist != "Unknown Artist" ? tert.artist : tert.title
            if let vid = tert.videoId {
                return await fetchRelatedTracks(videoId: vid, artist: tert.artist, title: tert.title)
            }
            return (try? await searchSongs(query: "\(label) songs", limit: 10)) ?? []
        }()

        // Resolve circular Artist cards for top 4 distinct artists listened to.
        let artistNames = distinctArtistSeeds.prefix(4).map { $0.artist }.filter { $0 != "Unknown Artist" }
        async let resolvedArtistsTask: [OnlineArtist] = {
            var collected: [OnlineArtist] = []
            var seenNames = Set<String>()
            await withTaskGroup(of: OnlineArtist?.self) { group in
                for name in artistNames {
                    group.addTask {
                        (try? await self.searchArtists(query: name, limit: 1))?.first
                    }
                }
                for await artist in group {
                    if let artist, seenNames.insert(artist.name.lowercased()).inserted {
                        collected.append(artist)
                    }
                }
            }
            return collected
        }()

        let (primaryRelated, secondaryRelated, tertiaryRelated, resolvedArtists) = await (
            primaryRelatedTask,
            secondaryRelatedTask,
            tertiaryRelatedTask,
            resolvedArtistsTask
        )

        // Merge followed artists + resolved listened artists (deduplicated)
        var topArtists: [OnlineArtist] = []
        var seenTopArtistNames = Set<String>()
        for artist in (followedArtists + resolvedArtists) {
            if seenTopArtistNames.insert(artist.name.lowercased()).inserted {
                topArtists.append(artist)
            }
        }

        // Helper to deduplicate tracks cleanly
        func deduplicate(_ list: [Track], excludingIds: Set<String> = []) -> [Track] {
            var seen = excludingIds
            var out: [Track] = []
            for track in list {
                let key = track.videoId ?? "\(track.title.lowercased())|\(track.artist.lowercased())"
                if seen.insert(key).inserted {
                    out.append(track)
                }
            }
            return out
        }

        // Interleave related songs across the user's listened artists for Quick Picks
        var interleavedQuick: [Track] = []
        let maxCount = max(primaryRelated.count, secondaryRelated.count, tertiaryRelated.count)
        for idx in 0..<maxCount {
            if idx < primaryRelated.count { interleavedQuick.append(primaryRelated[idx]) }
            if idx < secondaryRelated.count { interleavedQuick.append(secondaryRelated[idx]) }
            if idx < tertiaryRelated.count { interleavedQuick.append(tertiaryRelated[idx]) }
        }
        // Include a couple of the user's favorites/recent hits in Quick Picks if sparse
        let quickPicks = Array(deduplicate(interleavedQuick + favoriteTracks + recentTracks).prefix(12))

        // Top Picks for You: fresh discoveries (exclude the exact most-recent track so it feels fresh)
        let recentTopKey = primarySeed.videoId ?? "\(primarySeed.title.lowercased())|\(primarySeed.artist.lowercased())"
        let topPicksPool = secondaryRelated + primaryRelated.dropFirst(2) + tertiaryRelated
        let topPicksForYou = Array(deduplicate(topPicksPool + combinedSeeds, excludingIds: [recentTopKey]).prefix(10))

        // Because You Listened To <Primary Artist>
        let becauseYouListened = Array(deduplicate(primaryRelated).prefix(15))
        let moreLikeSecondary = Array(deduplicate(secondaryRelated).prefix(12))

        // Build 4 Personalized Mixes
        var mixes: [PersonalizedMix] = []
        let artistSummary = artistNames.prefix(3).joined(separator: ", ")
        let mix1Tracks = Array(deduplicate(recentTracks + primaryRelated).prefix(20))
        if !mix1Tracks.isEmpty {
            mixes.append(PersonalizedMix(
                id: "mix-heavy-rotation",
                title: "Heavy Rotation",
                subtitle: artistSummary.isEmpty ? "Your most played songs" : "Featuring \(artistSummary)",
                tag: "FOR YOU",
                tracks: mix1Tracks,
                queryFallback: "\(primaryLabel) hits"
            ))
        }

        let recentKeys = Set(recentTracks.compactMap(\.videoId))
        let discoveryPool = deduplicate(primaryRelated + secondaryRelated + tertiaryRelated, excludingIds: recentKeys)
        if !discoveryPool.isEmpty {
            mixes.append(PersonalizedMix(
                id: "mix-discovery",
                title: "Discovery Mix",
                subtitle: "New gems inspired by \(primaryLabel)",
                tag: "DISCOVER",
                tracks: Array(discoveryPool.prefix(20)),
                queryFallback: "\(primaryLabel) similar artists"
            ))
        }

        if !secondaryLabel.isEmpty {
            mixes.append(PersonalizedMix(
                id: "mix-artist-blend",
                title: "\(primaryLabel) & \(secondaryLabel)",
                subtitle: "A custom blend of your top artists",
                tag: "ARTIST MIX",
                tracks: Array(deduplicate(interleavedQuick).prefix(20)),
                queryFallback: "\(primaryLabel) \(secondaryLabel)"
            ))
        }

        let favMix = Array(deduplicate(favoriteTracks + tertiaryRelated).prefix(20))
        if !favMix.isEmpty {
            mixes.append(PersonalizedMix(
                id: "mix-favorites",
                title: "Favorites & Vibes",
                subtitle: "Songs you love & matching tracks",
                tag: "FAVORITES",
                tracks: favMix,
                queryFallback: "\(primaryLabel) chill"
            ))
        } else if let recentQuery = recentSearches.first, !recentQuery.isEmpty {
            mixes.append(PersonalizedMix(
                id: "mix-search",
                title: "\(recentQuery.capitalized) Mix",
                subtitle: "Inspired by your recent search",
                tag: "RECENT SEARCH",
                tracks: [],
                queryFallback: recentQuery
            ))
        }

        return PersonalizedHomeFeed(
            primarySeedLabel: primaryLabel,
            secondarySeedLabel: secondaryLabel,
            quickPicks: quickPicks,
            topPicksForYou: topPicksForYou,
            becauseYouListened: becauseYouListened,
            moreLikeSecondary: moreLikeSecondary,
            topArtists: topArtists,
            mixes: mixes,
            isPersonalized: true
        )
    }

    func fetchTrackDetails(videoId: String) async throws -> Track {
        await ensureConfig()
        let client = Self.directClients[0]
        let root = try await requestPlayer(videoId: videoId, client: client)

        guard let details = root["videoDetails"] as? [String: Any] else {
            throw OnlineError.unplayable("Track metadata unavailable for CID \(videoId).")
        }

        let title = (details["title"] as? String) ?? "Track \(videoId)"
        let artist = (details["author"] as? String) ?? "Unknown Artist"
        let channelId = details["channelId"] as? String
        let artistRefs = channelId.map { [TrackArtistRef(name: artist, id: $0)] } ?? []
        let lengthSeconds = Double((details["lengthSeconds"] as? String) ?? "0") ?? 0

        var thumbURL: URL?
        if let thumbContainer = details["thumbnail"] as? [String: Any],
           let thumbs = thumbContainer["thumbnails"] as? [[String: Any]],
           let lastUrl = thumbs.last?["url"] as? String {
            thumbURL = URL(string: lastUrl)
        }

        return Track(
            url: URL(string: "surmusic://track/\(videoId)")!,
            videoId: videoId,
            artworkURL: thumbURL,
            title: title,
            artist: artist,
            artistId: channelId,
            artists: artistRefs,
            album: "Sur Music",
            duration: lengthSeconds
        )
    }

    // MARK: - Stream Resolution (LastWave Direct Clients)

    private let cacheExpiryMargin: TimeInterval = 180
    private let totalResolutionTimeoutSeconds: TimeInterval = 14.0

    private func streamCacheKey(for videoId: String) -> String {
        "\(videoId)|\(isYouTubeSignedIn ? "auth" : "anon")"
    }

    private func effectiveExpiryDate(url: URL, expiresIn: Double) -> Date {
        let fromTTL = Date().addingTimeInterval(max(60, expiresIn))
        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let expireStr = comps.queryItems?.first(where: { $0.name == "expire" })?.value,
           let epoch = TimeInterval(expireStr) {
            return min(fromTTL, Date(timeIntervalSince1970: epoch))
        }
        return fromTTL
    }

    private func withResolutionTimeout<T: Sendable>(
        seconds: TimeInterval,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw OnlineError.classifiedFailure(.timeout, "Stream resolution timed out after \(Int(seconds))s")
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else {
                throw OnlineError.classifiedFailure(.timeout, "Stream resolution timed out")
            }
            return first
        }
    }

    private func probeStreamURL(
        _ url: URL,
        headers: [String: String]
    ) async -> (ok: Bool, statusCode: Int?, detail: String, durationMs: Int) {
        let t0 = CFAbsoluteTimeGetCurrent()
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        req.timeoutInterval = 1.2
        req.cachePolicy = .reloadIgnoringLocalCacheData
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }

        do {
            let (_, response) = try await apiSession.data(for: req)
            let ms = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
            if let http = response as? HTTPURLResponse {
                if (200...299).contains(http.statusCode) {
                    let mime = (http.mimeType ?? "").lowercased()
                    if mime.contains("text/html") {
                        return (false, http.statusCode, "Probe returned HTML instead of media", ms)
                    }
                    return (true, http.statusCode, "Probe HTTP \(http.statusCode)", ms)
                }
                if http.statusCode == 405 {
                    return (true, http.statusCode, "Probe HEAD 405 (allowed)", ms)
                }
                return (false, http.statusCode, "Probe rejected with HTTP \(http.statusCode)", ms)
            }
            return (true, nil, "Probe succeeded", ms)
        } catch {
            let ms = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
            return (false, nil, "Probe error: \(error.localizedDescription)", ms)
        }
    }

    private var streamLoudnessDb: [String: Double] = [:]

    func loudnessDb(for videoId: String) -> Double? {
        streamLoudnessDb[videoId]
    }

    private var lastAttemptLog: [String: [StreamAttemptEntry]] = [:]
    private var lastResolvedSource: [String: String] = [:]

    private func storeAttemptLog(videoId: String, source: String?, attempts: [StreamAttemptEntry]) {
        lastAttemptLog[videoId] = attempts
        if let source {
            lastResolvedSource[videoId] = source
        }
    }

    private static func classifyError(_ error: Error) -> PlaybackFailureKind {
        if let oe = error as? OnlineError {
            return oe.failureKind
        }
        return PlaybackFailureKind.classify(error: error)
    }

    func resolveStream(
        videoId: String,
        title: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        duration: TimeInterval = 0
    ) async throws -> (url: URL, headers: [String: String]) {
        let resolveStart = CFAbsoluteTimeGetCurrent()
        let startedAt = Date()
        let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cleanArtist = artist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        func publishReport(succeeded: Bool, source: String?, attempts: [StreamAttemptEntry], failureKind: PlaybackFailureKind? = nil, summary: String? = nil) {
            let totalMs = Int((CFAbsoluteTimeGetCurrent() - resolveStart) * 1000)
            let report = SongPlaybackReport(
                startedAt: startedAt,
                videoId: videoId,
                title: cleanTitle.isEmpty ? videoId : cleanTitle,
                artist: cleanArtist,
                signedIn: isYouTubeSignedIn,
                attempts: attempts,
                succeeded: succeeded,
                resolvedSource: source,
                failureKind: failureKind,
                failureSummary: summary,
                totalMs: totalMs
            )
            Task { @MainActor in
                PlaybackDiagnosticsStore.shared.record(report)
            }
        }

        let cacheKey = streamCacheKey(for: videoId)
        if let cached = streamCache[cacheKey], cached.expiresAt > Date().addingTimeInterval(cacheExpiryMargin) {
            let entry = StreamAttemptEntry(source: "YouTube(cache)", outcome: "ok", detail: "Account-keyed cache hit", durationMs: 0)
            publishReport(succeeded: true, source: "YouTube(cache)", attempts: [entry])
            return (cached.url, cached.headers)
        }
        if let existingTask = inflightStreamTasks[cacheKey] {
            let hit = try await existingTask.value
            publishReport(succeeded: true, source: "YouTube(shared)", attempts: lastAttemptLog[videoId] ?? [])
            return hit
        }

        let timeoutSecs = totalResolutionTimeoutSeconds
        let task = Task<(url: URL, headers: [String: String]), Error> {
            try await self.withResolutionTimeout(seconds: timeoutSecs) {
                var collectedAttempts: [StreamAttemptEntry] = []
                var lastError: Error = OnlineError.noStreamFound

                if await self.visitorData == nil {
                    await self.ensureConfig()
                }

                let firstPass = await self.resolveAcrossClients(videoId: videoId)
                collectedAttempts.append(contentsOf: firstPass.attempts)
                if let hit = firstPass.hit {
                    await self.storeAttemptLog(videoId: videoId, source: hit.source, attempts: collectedAttempts)
                    return (hit.url, hit.headers)
                }
                if let err = firstPass.lastError {
                    lastError = err
                }

                // Automatic recovery retry: refresh visitorData/config (respecting cooldown) and re-race
                await self.ensureConfig(force: true)
                let secondPass = await self.resolveAcrossClients(videoId: videoId)
                collectedAttempts.append(contentsOf: secondPass.attempts)
                if let retryHit = secondPass.hit {
                    await self.storeAttemptLog(videoId: videoId, source: retryHit.source, attempts: collectedAttempts)
                    return (retryHit.url, retryHit.headers)
                }
                if let err = secondPass.lastError {
                    lastError = err
                }

                await self.storeAttemptLog(videoId: videoId, source: nil, attempts: collectedAttempts)
                let kind = Self.classifyError(lastError)
                throw OnlineError.classifiedFailure(kind, lastError.localizedDescription)
            }
        }

        inflightStreamTasks[cacheKey] = task
        defer { inflightStreamTasks[cacheKey] = nil }
        do {
            let hit = try await task.value
            let source = lastResolvedSource[videoId] ?? "YouTube"
            publishReport(succeeded: true, source: source, attempts: lastAttemptLog[videoId] ?? [])
            return hit
        } catch {
            var attempts = lastAttemptLog[videoId] ?? []
            if let fallback = await resolveFallbackChain(
                videoId: videoId,
                title: cleanTitle,
                artist: cleanArtist,
                album: album ?? "",
                duration: duration,
                attempts: &attempts
            ) {
                publishReport(succeeded: true, source: fallback.source, attempts: attempts)
                return (fallback.url, fallback.headers)
            }
            let kind = Self.classifyError(error)
            publishReport(succeeded: false, source: nil, attempts: attempts, failureKind: kind, summary: error.localizedDescription)
            throw error
        }
    }

    private func lookupReplacementVideoId(for videoId: String) async -> String? {
        await ensureConfig()
        let endpoint = "\(Self.musicApi)/navigation/resolve_url?key=\(webApiKey)&prettyPrint=false"
        let body: [String: Any] = [
            "context": webContext(),
            "url": "https://music.youtube.com/watch?v=\(videoId)"
        ]
        guard let root = try? await postJSON(
            endpoint: endpoint,
            body: body,
            clientName: "WEB_REMIX",
            clientId: "67",
            clientVersion: webClientVersion,
            userAgent: Self.webUserAgent
        ) else { return nil }

        if let endpointObj = root["endpoint"] as? [String: Any],
           let watch = endpointObj["watchEndpoint"] as? [String: Any],
           let resolvedId = watch["videoId"] as? String,
           !resolvedId.isEmpty,
           resolvedId != videoId {
            return resolvedId
        }
        return nil
    }

    private func resolveFallbackChain(
        videoId: String,
        title: String,
        artist: String,
        album: String,
        duration: TimeInterval,
        attempts: inout [StreamAttemptEntry]
    ) async -> (url: URL, headers: [String: String], source: String)? {
        let hadBotOrRateFailure = attempts.contains {
            $0.failureKind == .botCheck || $0.failureKind == .rateLimit
        }

        if !hadBotOrRateFailure {
            // 1. Replacement video lookup via YouTube Music navigation/resolve_url
            let tResolve = CFAbsoluteTimeGetCurrent()
            if let replacementId = await lookupReplacementVideoId(for: videoId) {
                let pass = await resolveAcrossClients(videoId: replacementId)
                attempts.append(contentsOf: pass.attempts)
                let ms = Int((CFAbsoluteTimeGetCurrent() - tResolve) * 1000)
                if let hit = pass.hit {
                    attempts.append(StreamAttemptEntry(source: "ResolveURL", outcome: "ok", detail: "Replacement \(replacementId) via \(hit.source)", durationMs: ms))
                    return (hit.url, hit.headers, "ResolveURL(\(hit.source))")
                } else {
                    attempts.append(StreamAttemptEntry(source: "ResolveURL", outcome: "failed", failureKind: .noStream, detail: "Replacement \(replacementId) unplayable", durationMs: ms))
                }
            }

            // 2. Alternate matches from YouTube Music search
            if !title.isEmpty {
                let tSearch = CFAbsoluteTimeGetCurrent()
                let query = artist.isEmpty ? title : "\(title) \(artist)"
                if let matches = try? await searchSongs(query: query, limit: 6) {
                    let candidates = matches.filter { candidate in
                        guard let cid = candidate.videoId, cid != videoId else { return false }
                        if duration > 15 && candidate.duration > 15 {
                            return abs(candidate.duration - duration) <= 20
                        }
                        return true
                    }
                    for alt in candidates.prefix(2) {
                        guard let altId = alt.videoId else { continue }
                        let pass = await resolveAcrossClients(videoId: altId)
                        attempts.append(contentsOf: pass.attempts)
                        if let hit = pass.hit {
                            let ms = Int((CFAbsoluteTimeGetCurrent() - tSearch) * 1000)
                            attempts.append(StreamAttemptEntry(source: "AltSearch", outcome: "ok", detail: "Alternate \(altId) (\(alt.title))", durationMs: ms))
                            return (hit.url, hit.headers, "AltSearch(\(hit.source))")
                        }
                    }
                    let ms = Int((CFAbsoluteTimeGetCurrent() - tSearch) * 1000)
                    attempts.append(StreamAttemptEntry(source: "AltSearch", outcome: "failed", failureKind: .noStream, detail: "No playable alternate match", durationMs: ms))
                }
            }
        }

        // 3. JioSaavn fallback
        if !title.isEmpty && !artist.isEmpty {
            let tSaavn = CFAbsoluteTimeGetCurrent()
            if let saavnHit = await JioSaavnService.shared.resolveStream(
                title: title,
                artist: artist,
                album: album,
                expectedDuration: duration
            ) {
                let ms = Int((CFAbsoluteTimeGetCurrent() - tSaavn) * 1000)
                attempts.append(StreamAttemptEntry(source: "JioSaavn(fallback)", outcome: "ok", detail: "Fallback match succeeded", durationMs: ms))
                return (saavnHit.url, saavnHit.headers, "JioSaavn(fallback)")
            } else {
                let ms = Int((CFAbsoluteTimeGetCurrent() - tSaavn) * 1000)
                attempts.append(StreamAttemptEntry(source: "JioSaavn(fallback)", outcome: "failed", failureKind: .noStream, detail: "No JioSaavn match", durationMs: ms))
            }
        }

        return nil
    }

    private func recordClientSuccess(clientIndex: Int, videoId: String) {
        preferredClientIndex = clientIndex
        let clientName = Self.directClients[clientIndex].name
        clientCooldownUntil.removeValue(forKey: clientName)
        videoClientCooldownUntil.removeValue(forKey: "\(videoId)|\(clientName)")
    }

    private func recordClientFailure(clientName: String, videoId: String, kind: PlaybackFailureKind) {
        let now = Date()
        let videoKey = "\(videoId)|\(clientName)"
        switch kind {
        case .rateLimit:
            clientCooldownUntil[clientName] = now.addingTimeInterval(90)
        case .botCheck:
            clientCooldownUntil[clientName] = now.addingTimeInterval(60)
        case .network, .timeout:
            clientCooldownUntil[clientName] = now.addingTimeInterval(15)
        case .loginRequired, .ageRestricted, .regionRestricted, .unavailable, .noStream:
            videoClientCooldownUntil[videoKey] = now.addingTimeInterval(300)
        case .unknown:
            videoClientCooldownUntil[videoKey] = now.addingTimeInterval(60)
        }
    }

    private func orderedClientIndices(for videoId: String, attempts: inout [StreamAttemptEntry]) -> [Int] {
        let now = Date()
        let signedIn = isYouTubeSignedIn
        var baseOrder: [Int] = []
        if signedIn, let webIdx = Self.directClients.firstIndex(where: { $0.supportsAuthenticated }) {
            baseOrder.append(webIdx)
        }
        if Self.directClients.indices.contains(preferredClientIndex),
           !baseOrder.contains(preferredClientIndex) {
            baseOrder.append(preferredClientIndex)
        }
        for idx in Self.directClients.indices where !baseOrder.contains(idx) {
            baseOrder.append(idx)
        }

        var eligible: [Int] = []
        var cooledDown: [(idx: Int, until: Date)] = []

        for idx in baseOrder {
            let client = Self.directClients[idx]
            if client.requiresLogin && !signedIn {
                attempts.append(StreamAttemptEntry(
                    source: client.name,
                    outcome: "skipped",
                    detail: "Skipped (requires YouTube Music sign-in)"
                ))
                continue
            }
            if let globalUntil = clientCooldownUntil[client.name], globalUntil > now {
                let secs = Int(ceil(globalUntil.timeIntervalSince(now)))
                attempts.append(StreamAttemptEntry(
                    source: client.name,
                    outcome: "skipped",
                    detail: "Client in global cooldown (\(secs)s left)"
                ))
                cooledDown.append((idx, globalUntil))
                continue
            }
            let videoKey = "\(videoId)|\(client.name)"
            if let videoUntil = videoClientCooldownUntil[videoKey], videoUntil > now {
                let secs = Int(ceil(videoUntil.timeIntervalSince(now)))
                attempts.append(StreamAttemptEntry(
                    source: client.name,
                    outcome: "skipped",
                    detail: "Client in per-video cooldown (\(secs)s left)"
                ))
                cooledDown.append((idx, videoUntil))
                continue
            }
            eligible.append(idx)
        }

        if eligible.isEmpty, let soonest = cooledDown.min(by: { $0.until < $1.until }) {
            // Safety valve: never stall completely if all clients are cooling down
            eligible.append(soonest.idx)
        }
        return eligible
    }

    private func resolveAcrossClients(
        videoId: String
    ) async -> (hit: (url: URL, headers: [String: String], source: String)?, attempts: [StreamAttemptEntry], lastError: Error?) {
        var attempts: [StreamAttemptEntry] = []
        var lastError: Error?

        let ordered = orderedClientIndices(for: videoId, attempts: &attempts)
        guard let primaryIdx = ordered.first else {
            return (nil, attempts, OnlineError.noStreamFound)
        }

        // 1. Fast path: try the last known working (eligible) client first
        let primaryClient = Self.directClients[primaryIdx]
        let t0 = CFAbsoluteTimeGetCurrent()
        do {
            let hit = try await resolveWithClient(videoId: videoId, index: primaryIdx)
            let ms = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
            recordClientSuccess(clientIndex: primaryIdx, videoId: videoId)
            attempts.append(StreamAttemptEntry(source: primaryClient.name, outcome: "ok", detail: "Primary client succeeded", durationMs: ms))
            return ((hit.url, hit.headers, primaryClient.name), attempts, nil)
        } catch {
            let ms = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
            lastError = error
            let kind = Self.classifyError(error)
            let code = (error as? OnlineError)?.httpStatus
            recordClientFailure(clientName: primaryClient.name, videoId: videoId, kind: kind)
            attempts.append(StreamAttemptEntry(
                source: primaryClient.name,
                outcome: "failed",
                failureKind: kind,
                httpStatus: code,
                detail: error.localizedDescription,
                durationMs: ms
            ))
        }

        // 2. Race all remaining eligible clients in parallel so fallback takes 1 round-trip
        let remainingIndices = Array(ordered.dropFirst())
        guard !remainingIndices.isEmpty else {
            return (nil, attempts, lastError)
        }

        enum ClientOutcome: Sendable {
            case success(index: Int, clientName: String, url: URL, headers: [String: String], expiresIn: Double, durationMs: Int)
            case failure(clientName: String, kind: PlaybackFailureKind, httpStatus: Int?, detail: String, error: Error, durationMs: Int)
        }

        var winner: (index: Int, clientName: String, url: URL, headers: [String: String], expiresIn: Double)?
        await withTaskGroup(of: ClientOutcome.self) { group in
            for idx in remainingIndices {
                let client = Self.directClients[idx]
                group.addTask {
                    let start = CFAbsoluteTimeGetCurrent()
                    do {
                        let res = try await self.fetchStreamCandidate(videoId: videoId, client: client)
                        let ms = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)
                        return .success(index: idx, clientName: client.name, url: res.url, headers: res.headers, expiresIn: res.expiresIn, durationMs: ms)
                    } catch {
                        let ms = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)
                        let kind = Self.classifyError(error)
                        let code = (error as? OnlineError)?.httpStatus
                        return .failure(clientName: client.name, kind: kind, httpStatus: code, detail: error.localizedDescription, error: error, durationMs: ms)
                    }
                }
            }
            for await outcome in group {
                switch outcome {
                case .success(let idx, let clientName, let url, let headers, let expiresIn, let ms):
                    attempts.append(StreamAttemptEntry(source: clientName, outcome: "ok", detail: "Fallback client succeeded", durationMs: ms))
                    if winner == nil {
                        winner = (idx, clientName, url, headers, expiresIn)
                        group.cancelAll()
                    }
                case .failure(let clientName, let kind, let code, let detail, let err, let ms):
                    if !Task.isCancelled {
                        lastError = err
                        recordClientFailure(clientName: clientName, videoId: videoId, kind: kind)
                        attempts.append(StreamAttemptEntry(source: clientName, outcome: "failed", failureKind: kind, httpStatus: code, detail: detail, durationMs: ms))
                    }
                }
            }
        }

        if let winner {
            recordClientSuccess(clientIndex: winner.index, videoId: videoId)
            let cacheKey = streamCacheKey(for: videoId)
            streamCache[cacheKey] = CachedStream(
                url: winner.url,
                headers: winner.headers,
                expiresAt: effectiveExpiryDate(url: winner.url, expiresIn: winner.expiresIn)
            )
            return ((winner.url, winner.headers, winner.clientName), attempts, nil)
        }
        return (nil, attempts, lastError)
    }


    private func resolveWithClient(videoId: String, index: Int) async throws -> (url: URL, headers: [String: String]) {
        let client = Self.directClients[index]
        let res = try await fetchStreamCandidate(videoId: videoId, client: client)
        let cacheKey = streamCacheKey(for: videoId)
        streamCache[cacheKey] = CachedStream(
            url: res.url,
            headers: res.headers,
            expiresAt: effectiveExpiryDate(url: res.url, expiresIn: res.expiresIn)
        )
        return (res.url, res.headers)
    }

    private func fetchStreamCandidate(
        videoId: String,
        client: PlayerClient
    ) async throws -> (url: URL, headers: [String: String], expiresIn: Double) {
        let root = try await requestPlayer(videoId: videoId, client: client)
        if let playerConfig = root["playerConfig"] as? [String: Any],
           let audioConfig = playerConfig["audioConfig"] as? [String: Any],
           let db = (audioConfig["loudnessDb"] as? NSNumber)?.doubleValue ?? (audioConfig["perceptualLoudnessDb"] as? NSNumber)?.doubleValue {
            streamLoudnessDb[videoId] = db
        }
        let status = root["playabilityStatus"] as? [String: Any]
        let state = status?["status"] as? String

        guard state == "OK" else {
            let reason = (status?["reason"] as? String) ?? "Player status \(state ?? "unknown")"
            throw OnlineError.unplayable(reason, status: state)
        }

        guard let streamingData = root["streamingData"] as? [String: Any] else {
            throw OnlineError.noStreamFound
        }

        let adaptive = (streamingData["adaptiveFormats"] as? [[String: Any]]) ?? []
        let formats = (streamingData["formats"] as? [[String: Any]]) ?? []
        let allFormats = adaptive + formats

        // Prefer fast-buffering stereo AAC (audio/mp4 ~128-192 kbps, e.g. itag 140) for instant start
        let audioMP4 = allFormats.filter { fmt in
            let mime = (fmt["mimeType"] as? String ?? "").lowercased()
            return (fmt["url"] as? String) != nil && mime.contains("audio/mp4")
        }
        let fastStereoMP4 = audioMP4.filter {
            let br = $0["bitrate"] as? Int ?? 0
            return br > 90_000 && br <= 200_000
        }
        .sorted { ($0["bitrate"] as? Int ?? 0) > ($1["bitrate"] as? Int ?? 0) }
        let sortedMP4 = audioMP4.sorted { ($0["bitrate"] as? Int ?? 0) > ($1["bitrate"] as? Int ?? 0) }

        let fallbackPlayable = allFormats.filter { fmt in
            let mime = (fmt["mimeType"] as? String ?? "").lowercased()
            return (fmt["url"] as? String) != nil && (mime.contains("mp4") || mime.contains("audio/"))
        }
        .sorted { ($0["bitrate"] as? Int ?? 0) > ($1["bitrate"] as? Int ?? 0) }

        let chosenURL: URL? = {
            if let chosen = fastStereoMP4.first ?? sortedMP4.first ?? fallbackPlayable.first,
               let urlString = chosen["url"] as? String,
               let url = URL(string: urlString) {
                return url
            }
            if let hls = streamingData["hlsManifestUrl"] as? String,
               let hlsURL = URL(string: hls) {
                return hlsURL
            }
            return nil
        }()

        guard let streamURL = chosenURL else {
            throw OnlineError.noStreamFound
        }

        var headers: [String: String] = [
            "User-Agent": client.userAgent
        ]
        if let visitorData, !visitorData.isEmpty {
            headers["X-Goog-Visitor-Id"] = visitorData
        }
        let probe = await probeStreamURL(streamURL, headers: headers)
        if !probe.ok {
            if let status = probe.statusCode {
                throw OnlineError.httpError(status, probe.detail)
            }
            throw OnlineError.networkError(probe.detail)
        }
        let expiresIn = Double((streamingData["expiresInSeconds"] as? String) ?? "3600") ?? 3600
        return (streamURL, headers, expiresIn)
    }

    // MARK: - Synced Music Video Resolution (LastWave-native AVC/H.264 Architecture)

    struct VideoStreamOption: Identifiable, Hashable, Sendable {
        let id: Int
        let qualityLabel: String
        let height: Int
        let bitrate: Int
        let url: URL
        let headers: [String: String]
        let isAVC: Bool
    }

    struct VideoStreamBundle: Sendable {
        let resolvedVideoId: String
        let streams: [VideoStreamOption]
        let defaultStream: VideoStreamOption
        let introOffsetSeconds: TimeInterval
    }

    private var videoStreamCache: [String: (bundle: VideoStreamBundle, expiresAt: Date)] = [:]

    func resolveVideoStreams(
        videoId: String,
        title: String,
        artist: String,
        overrideVideoId: String? = nil
    ) async throws -> VideoStreamBundle {
        let cacheKey = "\(overrideVideoId ?? videoId)|\(title.lowercased())"
        if let cached = videoStreamCache[cacheKey], cached.expiresAt > Date().addingTimeInterval(60) {
            return cached.bundle
        }

        if visitorData == nil {
            await ensureConfig()
        }

        // Custom user YouTube URL/ID takes top priority; otherwise OMV / Music Video search
        let targetVideoId: String
        if let overrideVideoId, !overrideVideoId.isEmpty {
            targetVideoId = overrideVideoId
        } else if let omvId = await findCounterpartOMV(for: videoId) {
            targetVideoId = omvId
        } else if let searchedId = await searchMusicVideoId(title: title, artist: artist, excluding: videoId) {
            targetVideoId = searchedId
        } else {
            targetVideoId = videoId
        }

        async let bundleTask = fetchVideoBundleAcrossClients(videoId: targetVideoId)
        async let offsetTask = fetchSponsorBlockIntroOffset(videoId: targetVideoId, isCounterpart: targetVideoId != videoId)

        guard let rawBundle = await bundleTask else {
            throw OnlineError.noStreamFound
        }
        let introOffset = await offsetTask

        let finalBundle = VideoStreamBundle(
            resolvedVideoId: rawBundle.resolvedVideoId,
            streams: rawBundle.streams,
            defaultStream: rawBundle.defaultStream,
            introOffsetSeconds: introOffset
        )
        videoStreamCache[cacheKey] = (finalBundle, Date().addingTimeInterval(1800))
        return finalBundle
    }

    /// Tier 1: Inspects InnerTube /next to find the linked Official Music Video (MUSIC_VIDEO_TYPE_OMV)
    /// instead of playing the static album-cover Art Track (MUSIC_VIDEO_TYPE_ATV).
    private func findCounterpartOMV(for videoId: String) async -> String? {
        await ensureConfig()
        let endpoint = "\(Self.musicApi)/next?key=\(webApiKey)&prettyPrint=false"
        let body: [String: Any] = [
            "context": webContext(),
            "videoId": videoId
        ]
        guard let root = try? await postJSON(
            endpoint: endpoint,
            body: body,
            clientName: "WEB_REMIX",
            clientId: "67",
            clientVersion: webClientVersion,
            userAgent: Self.webUserAgent
        ) else {
            return nil
        }

        func musicVideoType(_ renderer: [String: Any]?) -> String? {
            let nav = renderer?["navigationEndpoint"] as? [String: Any]
            let watch = nav?["watchEndpoint"] as? [String: Any]
            let configs = watch?["watchEndpointMusicSupportedConfigs"] as? [String: Any]
            let musicConfig = configs?["watchEndpointMusicConfig"] as? [String: Any]
            return musicConfig?["musicVideoType"] as? String
        }

        func rendererVideoId(_ renderer: [String: Any]?) -> String? {
            if let direct = renderer?["videoId"] as? String, !direct.isEmpty {
                return direct
            }
            let nav = renderer?["navigationEndpoint"] as? [String: Any]
            let watch = nav?["watchEndpoint"] as? [String: Any]
            return watch?["videoId"] as? String
        }

        // Check if the track itself is already an Official Music Video
        if let currentNav = root["currentVideoEndpoint"] as? [String: Any],
           let watch = currentNav["watchEndpoint"] as? [String: Any],
           let configs = watch["watchEndpointMusicSupportedConfigs"] as? [String: Any],
           let musicConfig = configs["watchEndpointMusicConfig"] as? [String: Any],
           (musicConfig["musicVideoType"] as? String) == "MUSIC_VIDEO_TYPE_OMV" {
            return videoId
        }

        var wrappers: [[String: Any]] = []
        Self.collectObjects(named: "playlistPanelVideoWrapperRenderer", in: root, into: &wrappers)
        for wrapper in wrappers {
            let primary = (wrapper["primaryRenderer"] as? [String: Any])?["playlistPanelVideoRenderer"] as? [String: Any]
            let counterpartEntries = (wrapper["counterpart"] as? [[String: Any]]) ?? []
            let counterparts = counterpartEntries.compactMap {
                ($0["counterpartRenderer"] as? [String: Any])?["playlistPanelVideoRenderer"] as? [String: Any]
            }

            let primaryId = rendererVideoId(primary)
            let matchesTrack = primaryId == videoId || counterparts.contains { rendererVideoId($0) == videoId }
            guard matchesTrack else { continue }

            if let primaryId, musicVideoType(primary) == "MUSIC_VIDEO_TYPE_OMV" {
                return primaryId
            }
            for counterpart in counterparts {
                if let cpId = rendererVideoId(counterpart), musicVideoType(counterpart) == "MUSIC_VIDEO_TYPE_OMV" {
                    return cpId
                }
            }
        }
        return nil
    }


    private func fetchSponsorBlockIntroOffset(videoId: String, isCounterpart: Bool) async -> TimeInterval {
        guard isCounterpart,
              let url = URL(string: "https://sponsor.ajay.app/api/skipSegments?videoID=\(videoId)&category=music_offtopic") else {
            return 0
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3
        guard let (data, response) = try? await apiSession.data(for: req),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let segments = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return 0
        }
        for seg in segments {
            if let times = seg["segment"] as? [Double], times.count >= 2, times[0] < 10, times[1] > times[0] {
                return times[1]
            }
        }
        return 0
    }

    private static func collectObjects(named key: String, in node: Any, into out: inout [[String: Any]]) {
        if let dict = node as? [String: Any] {
            if let match = dict[key] as? [String: Any] {
                out.append(match)
            }
            for value in dict.values {
                collectObjects(named: key, in: value, into: &out)
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                collectObjects(named: key, in: item, into: &out)
            }
        }
    }

    private func fetchVideoBundleAcrossClients(videoId: String) async -> VideoStreamBundle? {
        // Race video-capable clients in parallel (ANDROID_VR, VISIONOS, IOS, ANDROID)
        // and pick the bundle with the highest max resolution (1080p–4K).
        let videoClientNames: Set<String> = ["ANDROID_VR", "VISIONOS", "IOS", "ANDROID"]
        let indices = Self.directClients.indices.filter { videoClientNames.contains(Self.directClients[$0].name) }

        let bundles: [VideoStreamBundle] = await withTaskGroup(of: VideoStreamBundle?.self) { group in
            for idx in indices {
                group.addTask {
                    try? await self.fetchVideoCandidate(videoId: videoId, client: Self.directClients[idx])
                }
            }
            var collected: [VideoStreamBundle] = []
            for await result in group {
                if let result {
                    collected.append(result)
                }
            }
            return collected
        }

        return bundles.max { lhs, rhs in
            let lMax = lhs.streams.first?.height ?? 0
            let rMax = rhs.streams.first?.height ?? 0
            if lMax != rMax { return lMax < rMax }
            return lhs.streams.count < rhs.streams.count
        }
    }

    private func fetchVideoCandidate(videoId: String, client: PlayerClient) async throws -> VideoStreamBundle {
        let root = try await requestPlayer(videoId: videoId, client: client)
        if let playerConfig = root["playerConfig"] as? [String: Any],
           let audioConfig = playerConfig["audioConfig"] as? [String: Any],
           let db = (audioConfig["loudnessDb"] as? NSNumber)?.doubleValue ?? (audioConfig["perceptualLoudnessDb"] as? NSNumber)?.doubleValue {
            streamLoudnessDb[videoId] = db
        }
        let status = root["playabilityStatus"] as? [String: Any]
        guard (status?["status"] as? String) == "OK",
              let streamingData = root["streamingData"] as? [String: Any] else {
            throw OnlineError.noStreamFound
        }

        let adaptive = (streamingData["adaptiveFormats"] as? [[String: Any]]) ?? []
        let formats = (streamingData["formats"] as? [[String: Any]]) ?? []
        let allFormats = adaptive + formats

        var headers: [String: String] = ["User-Agent": client.userAgent]
        if let visitorData, !visitorData.isEmpty {
            headers["X-Goog-Visitor-Id"] = visitorData
        }

        var byHeight: [Int: VideoStreamOption] = [:]
        for fmt in allFormats {
            let mime = (fmt["mimeType"] as? String ?? "").lowercased()
            guard mime.contains("video/mp4") || mime.contains("video/"),
                  let urlStr = fmt["url"] as? String,
                  let url = URL(string: urlStr),
                  let height = fmt["height"] as? Int, height > 0 else {
                continue
            }
            let isAVC = mime.contains("avc1") || mime.contains("mp4")
            // Only keep AVC/MP4 streams so macOS AVPlayerLayer uses hardware VideoToolbox decoding
            guard isAVC else { continue }

            let bitrate = fmt["bitrate"] as? Int ?? 0
            let itag = fmt["itag"] as? Int ?? height
            let option = VideoStreamOption(
                id: itag,
                qualityLabel: Self.videoQualityLabel(for: height),
                height: height,
                bitrate: bitrate,
                url: url,
                headers: headers,
                isAVC: mime.contains("avc1")
            )

            if let existing = byHeight[height] {
                if (option.isAVC && !existing.isAVC) || (option.isAVC == existing.isAVC && option.bitrate > existing.bitrate) {
                    byHeight[height] = option
                }
            } else {
                byHeight[height] = option
            }
        }

        // If adaptiveFormats only yielded <= 480p (e.g. progressive itag 18 360p) and an HLS manifest is present,
        // parse the HLS master playlist to extract locked 720p / 1080p / 1440p / 2160p variants!
        let maxDirectHeight = byHeight.keys.max() ?? 0
        if maxDirectHeight < 720,
           let hlsStr = streamingData["hlsManifestUrl"] as? String,
           let hlsURL = URL(string: hlsStr) {
            let hlsOptions = await fetchHLSVariants(from: hlsURL, headers: headers)
            for opt in hlsOptions where byHeight[opt.height] == nil {
                byHeight[opt.height] = opt
            }
        }

        let sorted = byHeight.values.sorted { $0.height > $1.height }
        guard !sorted.isEmpty else {
            throw OnlineError.noStreamFound
        }

        // Default to crisp 1080p or 720p for instant, zero-lag hardware decoding
        let defaultStream = sorted.first(where: { $0.height == 1080 })
            ?? sorted.first(where: { $0.height == 720 })
            ?? sorted.first(where: { $0.height <= 1080 })
            ?? sorted.first!

        return VideoStreamBundle(
            resolvedVideoId: videoId,
            streams: sorted,
            defaultStream: defaultStream,
            introOffsetSeconds: 0
        )
    }

    private func fetchHLSVariants(from masterURL: URL, headers: [String: String]) async -> [VideoStreamOption] {
        var req = URLRequest(url: masterURL)
        req.timeoutInterval = 6
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        guard let (data, response) = try? await apiSession.data(for: req),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let text = String(data: data, encoding: .utf8) else {
            return []
        }

        var options: [Int: VideoStreamOption] = [:]
        let lines = text.components(separatedBy: .newlines)
        var pendingHeight: Int?
        var pendingBitrate: Int = 0
        var pendingAVC: Bool = false

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                pendingHeight = nil
                pendingBitrate = 0
                pendingAVC = line.lowercased().contains("avc1")

                if let resRange = line.range(of: #"RESOLUTION=\d+x(\d+)"#, options: .regularExpression) {
                    let match = String(line[resRange])
                    if let xIdx = match.lastIndex(of: "x") {
                        pendingHeight = Int(match[match.index(after: xIdx)...])
                    }
                }
                if let bwRange = line.range(of: #"BANDWIDTH=(\d+)"#, options: .regularExpression) {
                    let match = String(line[bwRange])
                    if let eqIdx = match.firstIndex(of: "=") {
                        pendingBitrate = Int(match[match.index(after: eqIdx)...]) ?? 0
                    }
                }
            } else if !line.isEmpty && !line.hasPrefix("#"),
                      let height = pendingHeight, height > 0,
                      let variantURL = URL(string: line) {
                let option = VideoStreamOption(
                    id: 10_000 + height,
                    qualityLabel: Self.videoQualityLabel(for: height),
                    height: height,
                    bitrate: pendingBitrate,
                    url: variantURL,
                    headers: headers,
                    isAVC: pendingAVC
                )
                if let existing = options[height] {
                    if (option.isAVC && !existing.isAVC) || (option.isAVC == existing.isAVC && option.bitrate > existing.bitrate) {
                        options[height] = option
                    }
                } else {
                    options[height] = option
                }
                pendingHeight = nil
            }
        }
        return Array(options.values)
    }

    private static func videoQualityLabel(for height: Int) -> String {
        switch height {
        case 2160: return "2160p (4K)"
        case 1440: return "1440p (2K)"
        case 1080: return "1080p HD"
        case 720: return "720p HD"
        default: return "\(height)p"
        }
    }

    private func searchMusicVideoId(title: String, artist: String, excluding excludedId: String) async -> String? {
        let cleanTitle = title.replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let query = artist != "Unknown Artist" ? "\(artist) \(cleanTitle) official music video" : "\(cleanTitle) official music video"

        // Try YouTube Music Video search filter first (returns real music videos, not Art Track photos)
        await ensureConfig()
        let ytMusicEndpoint = "\(Self.musicApi)/search?key=\(webApiKey)&prettyPrint=false"
        let ytMusicBody: [String: Any] = [
            "context": webContext(),
            "query": query,
            "params": "EgWKAQIQAWoKEAkQBRAKEAMQBA=="
        ]
        if let root = try? await postJSON(
            endpoint: ytMusicEndpoint,
            body: ytMusicBody,
            clientName: "WEB_REMIX",
            clientId: "67",
            clientVersion: webClientVersion,
            userAgent: Self.webUserAgent
        ) {
            let candidates = Self.parseSongRenderers(from: root)
            if let best = candidates.first(where: {
                guard let vid = $0.videoId, vid != excludedId else { return false }
                let lowerArtist = $0.artist.lowercased()
                return !lowerArtist.hasSuffix("- topic") && !lowerArtist.contains("topic")
            })?.videoId {
                return best
            }
        }

        // Fallback to standard YouTube search
        let client = Self.directClients[preferredClientIndex]
        let endpoint = "\(Self.youtubeApi)/search?key=\(client.apiKey)&prettyPrint=false"
        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB",
                    "clientVersion": "2.20250601.00.00",
                    "hl": "en",
                    "gl": "US"
                ]
            ],
            "query": query
        ]
        guard let root = try? await postJSON(
            endpoint: endpoint,
            body: body,
            clientName: "WEB",
            clientId: "1",
            clientVersion: "2.20250601.00.00",
            userAgent: Self.webUserAgent
        ) else {
            return nil
        }
        return Self.extractFirstVideoId(from: root, excluding: excludedId)
    }

    private static func extractFirstVideoId(from node: Any, excluding excludedId: String) -> String? {
        if let dict = node as? [String: Any] {
            if let vid = dict["videoId"] as? String, !vid.isEmpty, vid != excludedId, dict["title"] != nil {
                return vid
            }
            for value in dict.values {
                if let found = extractFirstVideoId(from: value, excluding: excludedId) {
                    return found
                }
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                if let found = extractFirstVideoId(from: item, excluding: excludedId) {
                    return found
                }
            }
        }
        return nil
    }


    private func requestPlayer(videoId: String, client: PlayerClient) async throws -> [String: Any] {
        var clientObj: [String: Any] = [
            "clientName": client.name,
            "clientVersion": client.version,
            "hl": "en",
            "gl": "US"
        ]
        if let osName = client.osName { clientObj["osName"] = osName }
        if let osVersion = client.osVersion { clientObj["osVersion"] = osVersion }
        if let deviceMake = client.deviceMake { clientObj["deviceMake"] = deviceMake }
        if let deviceModel = client.deviceModel { clientObj["deviceModel"] = deviceModel }
        if let sdk = client.androidSdkVersion { clientObj["androidSdkVersion"] = sdk }
        if client.supportsAuthenticated, let visitorData, !visitorData.isEmpty {
            clientObj["visitorData"] = visitorData
        }

        let body: [String: Any] = [
            "context": ["client": clientObj],
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true
        ]

        let endpoint = client.supportsAuthenticated
            ? "\(Self.musicApi)/player?key=\(webApiKey)&prettyPrint=false"
            : "\(Self.youtubeApi)/player?key=\(client.apiKey)&prettyPrint=false"
        return try await postJSON(
            endpoint: endpoint,
            body: body,
            clientName: client.name,
            clientId: client.clientId,
            clientVersion: client.supportsAuthenticated ? webClientVersion : client.version,
            userAgent: client.userAgent,
            useYouTubeAuth: client.supportsAuthenticated
        )
    }

    private func makeSapisidHash(sapisid: String, origin: String = musicOrigin) -> String {
        let timestamp = Int(Date().timeIntervalSince1970)
        let input = "\(timestamp) \(sapisid) \(origin)"
        let digest = Insecure.SHA1.hash(data: Data(input.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(timestamp)_\(hex)"
    }

    // MARK: - HTTP & Context Helpers

    private func webContext() -> [String: Any] {
        var clientObj: [String: Any] = [
            "clientName": "WEB_REMIX",
            "clientVersion": webClientVersion,
            "hl": "en",
            "gl": "US"
        ]
        if let visitorData, !visitorData.isEmpty {
            clientObj["visitorData"] = visitorData
        }
        return ["client": clientObj]
    }

    private func postJSON(
        endpoint: String,
        body: [String: Any],
        clientName: String,
        clientId: String,
        clientVersion: String,
        userAgent: String,
        useYouTubeAuth: Bool = false
    ) async throws -> [String: Any] {
        guard let url = URL(string: endpoint) else {
            throw OnlineError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(clientId, forHTTPHeaderField: "X-YouTube-Client-Name")
        req.setValue(clientVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
        if clientName == "WEB_REMIX" {
            req.setValue(Self.musicOrigin, forHTTPHeaderField: "Origin")
            req.setValue("\(Self.musicOrigin)/", forHTTPHeaderField: "Referer")
        }
        if useYouTubeAuth, let cookie = authCookie, let sapisid = authSapisid, !cookie.isEmpty, !sapisid.isEmpty {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
            req.setValue(makeSapisidHash(sapisid: sapisid), forHTTPHeaderField: "Authorization")
            req.setValue(Self.musicOrigin, forHTTPHeaderField: "X-Origin")
        }
        if let visitorData, !visitorData.isEmpty {
            req.setValue(visitorData, forHTTPHeaderField: "X-Goog-Visitor-Id")
        }

        let maxRateLimitRetries = 2
        var lastHTTPStatus = 0

        for attempt in 0...maxRateLimitRetries {
            let (data, response) = try await apiSession.data(for: req)
            if let http = response as? HTTPURLResponse {
                lastHTTPStatus = http.statusCode
                if http.statusCode == 429 && attempt < maxRateLimitRetries {
                    let retryAfter = http.value(forHTTPHeaderField: "Retry-After")
                        .flatMap(Double.init)
                        .map { min(max($0, 0.5), 6.0) }
                    let baseDelay = retryAfter ?? (0.6 * pow(2.0, Double(attempt)))
                    let jitter = Double.random(in: 0.05...0.45)
                    let sleepNs = UInt64((baseDelay + jitter) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: sleepNs)
                    try Task.checkCancellation()
                    continue
                }
                if !(200...299).contains(http.statusCode) {
                    throw OnlineError.httpError(http.statusCode, "InnerTube HTTP \(http.statusCode)")
                }
            }

            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw OnlineError.networkError("Invalid JSON response from InnerTube.")
            }
            return json
        }

        throw OnlineError.httpError(lastHTTPStatus == 0 ? 429 : lastHTTPStatus, "Rate limited after retries")
    }

    // MARK: - JSON Parsing

    private static func parseSongRenderers(from root: Any) -> [Track] {
        var results: [Track] = []
        var seenVideoIds = Set<String>()
        collectSongRenderers(from: root, into: &results, seen: &seenVideoIds)
        return results
    }

    private static func parseArtistRenderers(from root: Any) -> [OnlineArtist] {
        var results: [OnlineArtist] = []
        var seenIds = Set<String>()
        collectArtistRenderers(from: root, into: &results, seen: &seenIds)
        return results
    }

    private static func parseTwoRowAlbums(from root: Any) -> [OnlineAlbum] {
        var results: [OnlineAlbum] = []
        var seenIds = Set<String>()
        collectTwoRowAlbums(from: root, into: &results, seen: &seenIds)
        return results
    }

    private static func collectTwoRowAlbums(from node: Any, into results: inout [OnlineAlbum], seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let renderer = dict["musicTwoRowItemRenderer"] as? [String: Any],
               let nav = renderer["navigationEndpoint"] as? [String: Any],
               let browse = nav["browseEndpoint"] as? [String: Any],
               let browseId = browse["browseId"] as? String,
               (browseId.hasPrefix("MPREb_") || browseId.hasPrefix("OLAK")),
               seen.insert(browseId).inserted {
                let titleRuns = (renderer["title"] as? [String: Any])?["runs"] as? [[String: Any]]
                let title = titleRuns?.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines) ?? "Album"

                let subRuns = (renderer["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]]
                let subtitle = subRuns?.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines) ?? "Album"

                let artworkURL = extractThumbnailURL(from: renderer["thumbnailRenderer"])
                results.append(OnlineAlbum(id: browseId, title: title, subtitle: subtitle, artworkURL: artworkURL))
            } else if let renderer = dict["musicResponsiveListItemRenderer"] as? [String: Any],
                      let nav = renderer["navigationEndpoint"] as? [String: Any],
                      let browse = nav["browseEndpoint"] as? [String: Any],
                      let browseId = browse["browseId"] as? String,
                      (browseId.hasPrefix("MPREb_") || browseId.hasPrefix("OLAK")),
                      seen.insert(browseId).inserted {
                var title = "Album"
                var subtitle = "Album"
                if let flexColumns = renderer["flexColumns"] as? [[String: Any]] {
                    if flexColumns.indices.contains(0) {
                        let t = extractColumnRuns(flexColumns[0]).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                        if !t.isEmpty { title = t }
                    }
                    if flexColumns.indices.contains(1) {
                        let s = extractColumnRuns(flexColumns[1]).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                        if !s.isEmpty { subtitle = s }
                    }
                }
                let artworkURL = extractThumbnailURL(from: renderer["thumbnail"])
                results.append(OnlineAlbum(id: browseId, title: title, subtitle: subtitle, artworkURL: artworkURL))
            }
            for value in dict.values {
                collectTwoRowAlbums(from: value, into: &results, seen: &seen)
            }
        } else if let array = node as? [Any] {
            for item in array {
                collectTwoRowAlbums(from: item, into: &results, seen: &seen)
            }
        }
    }

    private static func parseTwoRowArtists(from root: Any, excludingId: String) -> [OnlineArtist] {
        var results: [OnlineArtist] = []
        var seenIds = Set<String>([excludingId])
        collectTwoRowArtists(from: root, into: &results, seen: &seenIds)
        return results
    }

    private static func collectTwoRowArtists(from node: Any, into results: inout [OnlineArtist], seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let renderer = dict["musicTwoRowItemRenderer"] as? [String: Any],
               let nav = renderer["navigationEndpoint"] as? [String: Any],
               let browse = nav["browseEndpoint"] as? [String: Any],
               let browseId = browse["browseId"] as? String,
               browseId.hasPrefix("UC"),
               seen.insert(browseId).inserted {
                let titleRuns = (renderer["title"] as? [String: Any])?["runs"] as? [[String: Any]]
                let name = titleRuns?.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines) ?? "Artist"
                let subRuns = (renderer["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]]
                let subtitle = subRuns?.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines) ?? "Artist"
                let artworkURL = extractThumbnailURL(from: renderer["thumbnailRenderer"])
                results.append(OnlineArtist(id: browseId, name: name, subtitle: subtitle, artworkURL: artworkURL))
            }
            for value in dict.values {
                collectTwoRowArtists(from: value, into: &results, seen: &seen)
            }
        } else if let array = node as? [Any] {
            for item in array {
                collectTwoRowArtists(from: item, into: &results, seen: &seen)
            }
        }
    }

    private static func extractThumbnailURL(from container: Any?) -> URL? {
        guard let thumb = container as? [String: Any],
              let mThumb = thumb["musicThumbnailRenderer"] as? [String: Any],
              let tContainer = mThumb["thumbnail"] as? [String: Any],
              let thumbs = tContainer["thumbnails"] as? [[String: Any]],
              let urlStr = thumbs.last?["url"] as? String else {
            return nil
        }
        let upscaled = urlStr.replacingOccurrences(of: "w120-h120", with: "w544-h544")
            .replacingOccurrences(of: "w60-h60", with: "w544-h544")
        return URL(string: upscaled)
    }

    private static func collectArtistRenderers(from node: Any, into results: inout [OnlineArtist], seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let renderer = dict["musicResponsiveListItemRenderer"] as? [String: Any],
               let nav = renderer["navigationEndpoint"] as? [String: Any],
               let browse = nav["browseEndpoint"] as? [String: Any],
               let browseId = browse["browseId"] as? String,
               !browseId.isEmpty,
               seen.insert(browseId).inserted {
                var name = "Unknown Artist"
                var subtitle = "Artist"
                if let flexColumns = renderer["flexColumns"] as? [[String: Any]] {
                    if flexColumns.indices.contains(0) {
                        let t = extractColumnRuns(flexColumns[0]).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                        if !t.isEmpty { name = t }
                    }
                    if flexColumns.indices.contains(1) {
                        let sub = extractColumnRuns(flexColumns[1]).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                        if !sub.isEmpty { subtitle = sub }
                    }
                }
                var artworkURL: URL?
                if let thumb = renderer["thumbnail"] as? [String: Any],
                   let mThumb = thumb["musicThumbnailRenderer"] as? [String: Any],
                   let tContainer = mThumb["thumbnail"] as? [String: Any],
                   let thumbs = tContainer["thumbnails"] as? [[String: Any]],
                   let urlStr = thumbs.last?["url"] as? String {
                    let upscaled = urlStr.replacingOccurrences(of: "w120-h120", with: "w544-h544")
                        .replacingOccurrences(of: "w60-h60", with: "w544-h544")
                    artworkURL = URL(string: upscaled)
                }
                results.append(OnlineArtist(id: browseId, name: name, subtitle: subtitle, artworkURL: artworkURL))
            }
            for value in dict.values {
                collectArtistRenderers(from: value, into: &results, seen: &seen)
            }
        } else if let array = node as? [Any] {
            for item in array {
                collectArtistRenderers(from: item, into: &results, seen: &seen)
            }
        }
    }

    private static func parsePlaylistPanelRenderers(from root: Any) -> [Track] {
        var results: [Track] = []
        var seen = Set<String>()
        collectPanelRenderers(from: root, into: &results, seen: &seen)
        return results
    }

    private static func collectPanelRenderers(from node: Any, into results: inout [Track], seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let panel = dict["playlistPanelVideoRenderer"] as? [String: Any],
               let vid = panel["videoId"] as? String,
               !vid.isEmpty,
               seen.insert(vid).inserted {
                let titleRuns = (panel["title"] as? [String: Any])?["runs"] as? [[String: Any]]
                let title = titleRuns?.compactMap { $0["text"] as? String }.joined() ?? "Track \(vid)"

                let bylineRuns = (panel["longBylineText"] as? [String: Any])?["runs"] as? [[String: Any]]
                    ?? (panel["shortBylineText"] as? [String: Any])?["runs"] as? [[String: Any]]
                let artistRefs = extractArtistRefs(from: bylineRuns ?? [])
                let artist = artistRefs.first?.name ?? (bylineRuns?.first?["text"] as? String) ?? "Unknown Artist"
                let artistId = artistRefs.first(where: { $0.id != nil })?.id

                let lengthRuns = (panel["lengthText"] as? [String: Any])?["runs"] as? [[String: Any]]
                let lengthText = lengthRuns?.compactMap { $0["text"] as? String }.joined() ?? ""
                let duration = parseDurationString(lengthText) ?? 0

                var artworkURL: URL?
                if let tContainer = panel["thumbnail"] as? [String: Any],
                   let thumbs = tContainer["thumbnails"] as? [[String: Any]],
                   let urlStr = thumbs.last?["url"] as? String {
                    let upscaled = urlStr.replacingOccurrences(of: "w120-h120", with: "w544-h544")
                        .replacingOccurrences(of: "w60-h60", with: "w544-h544")
                    artworkURL = URL(string: upscaled)
                }

                results.append(Track(
                    url: URL(string: "surmusic://track/\(vid)")!,
                    videoId: vid,
                    artworkURL: artworkURL,
                    title: title,
                    artist: artist,
                    artistId: artistId,
                    artists: artistRefs,
                    album: "Up Next Radio",
                    duration: duration
                ))
            }
            for value in dict.values {
                collectPanelRenderers(from: value, into: &results, seen: &seen)
            }
        } else if let array = node as? [Any] {
            for item in array {
                collectPanelRenderers(from: item, into: &results, seen: &seen)
            }
        }
    }

    private static func collectSongRenderers(from node: Any, into results: inout [Track], seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let renderer = dict["musicResponsiveListItemRenderer"] as? [String: Any],
               let track = parseResponsiveItem(renderer),
               let vid = track.videoId,
               seen.insert(vid).inserted {
                results.append(track)
            }
            for value in dict.values {
                collectSongRenderers(from: value, into: &results, seen: &seen)
            }
        } else if let array = node as? [Any] {
            for item in array {
                collectSongRenderers(from: item, into: &results, seen: &seen)
            }
        }
    }

    private static func parseResponsiveItem(_ renderer: [String: Any]) -> Track? {
        // Extract videoId from playlistItemData, overlay, navigationEndpoint, or flexColumns[0]
        var videoId: String?
        if let itemData = renderer["playlistItemData"] as? [String: Any],
           let vid = itemData["videoId"] as? String {
            videoId = vid
        }
        if videoId == nil,
           let nav = renderer["navigationEndpoint"] as? [String: Any],
           let watch = nav["watchEndpoint"] as? [String: Any],
           let vid = watch["videoId"] as? String {
            videoId = vid
        }
        if videoId == nil,
           let overlay = renderer["overlay"] as? [String: Any],
           let playBtn = overlay["musicItemThumbnailOverlayRenderer"] as? [String: Any],
           let content = playBtn["content"] as? [String: Any],
           let btnRenderer = content["musicPlayButtonRenderer"] as? [String: Any],
           let nav = btnRenderer["playNavigationEndpoint"] as? [String: Any],
           let watch = nav["watchEndpoint"] as? [String: Any],
           let vid = watch["videoId"] as? String {
            videoId = vid
        }
        if videoId == nil,
           let flexColumns = renderer["flexColumns"] as? [[String: Any]],
           let firstCol = flexColumns.first,
           let colRenderer = firstCol["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any],
           let textObj = colRenderer["text"] as? [String: Any],
           let runs = textObj["runs"] as? [[String: Any]],
           let firstRun = runs.first,
           let nav = firstRun["navigationEndpoint"] as? [String: Any],
           let watch = nav["watchEndpoint"] as? [String: Any],
           let vid = watch["videoId"] as? String {
            videoId = vid
        }
        guard let vid = videoId, !vid.isEmpty else { return nil }

        // Extract flexColumns text
        var title = "Unknown Title"
        var artist = "Unknown Artist"
        var artistId: String?
        var artistRefs: [TrackArtistRef] = []
        var album = "Sur Music"
        var duration: TimeInterval = 0

        if let flexColumns = renderer["flexColumns"] as? [[String: Any]] {
            if flexColumns.indices.contains(0) {
                title = extractColumnRuns(flexColumns[0]).joined()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if flexColumns.indices.contains(1) {
                let rawRuns = extractColumnRunObjects(flexColumns[1])
                let extractedArtists = extractArtistRefs(from: rawRuns)
                if !extractedArtists.isEmpty {
                    artistRefs = extractedArtists
                    artist = extractedArtists.map(\.name).joined(separator: ", ")
                    artistId = extractedArtists.first(where: { $0.id != nil })?.id
                }
                let runs = extractColumnRuns(flexColumns[1])
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty && $0 != "•" && $0 != "·" && $0 != "Song" && $0 != "Video" }
                if artist == "Unknown Artist", let first = runs.first {
                    artist = first
                }
                for item in runs.dropFirst() {
                    if let parsedDuration = parseDurationString(item) {
                        duration = parsedDuration
                    } else if album == "Sur Music", !item.contains("plays"), !item.contains("views") {
                        album = item
                    }
                }
            }
        }

        if let fixedColumns = renderer["fixedColumns"] as? [[String: Any]],
           let firstFixed = fixedColumns.first {
            let fixedText = extractColumnRuns(firstFixed).joined()
            if let parsed = parseDurationString(fixedText) {
                duration = parsed
            }
        }

        // Extract highest-resolution thumbnail
        var artworkURL: URL?
        if let thumb = renderer["thumbnail"] as? [String: Any],
           let mThumb = thumb["musicThumbnailRenderer"] as? [String: Any],
           let tContainer = mThumb["thumbnail"] as? [String: Any],
           let thumbs = tContainer["thumbnails"] as? [[String: Any]],
           let urlStr = thumbs.last?["url"] as? String {
            let upscaled = urlStr.replacingOccurrences(of: "w120-h120", with: "w544-h544")
                .replacingOccurrences(of: "w60-h60", with: "w544-h544")
            artworkURL = URL(string: upscaled)
        }

        return Track(
            url: URL(string: "surmusic://track/\(vid)")!,
            videoId: vid,
            artworkURL: artworkURL,
            title: title.isEmpty ? "Track \(vid)" : title,
            artist: artist,
            artistId: artistId,
            artists: artistRefs,
            album: album,
            duration: duration
        )
    }

    #if DEBUG
    static func runArtistResolutionSelfChecks() {
        let axixNorm = normalizeArtistName("Axix")
        let axisNorm = normalizeArtistName("AXIS")
        assert(axixNorm != axisNorm, "Axix must not match AXIS")

        let weekndA = normalizeArtistName("The Weeknd")
        let weekndB = normalizeArtistName("Weeknd")
        assert(weekndA != weekndB, "Similar English names must not match loosely")

        let nepaliA = normalizeArtistName("  नेपथ्य  ")
        let nepaliB = normalizeArtistName("नेपथ्य")
        assert(nepaliA == nepaliB && !nepaliA.isEmpty, "Nepali/Devanagari script must normalise cleanly")

        let twoArtistRuns: [[String: Any]] = [
            [
                "text": "Axix",
                "navigationEndpoint": ["browseEndpoint": ["browseId": "UCaxix1234567890"]]
            ],
            ["text": " & "],
            [
                "text": "Sajjan Raj Vaidya",
                "navigationEndpoint": ["browseEndpoint": ["browseId": "UCsajjan09876543"]]
            ]
        ]
        let refs = extractArtistRefs(from: twoArtistRuns)
        assert(refs.count == 2 && refs[0].id == "UCaxix1234567890" && refs[1].id == "UCsajjan09876543", "Two-artist track must retain primary and secondary browseIds")

        let legacyJSON = #"{"id":"11111111-1111-1111-1111-111111111111","url":"surmusic://track/abc","title":"Muskan","artist":"Axix"}"#.data(using: .utf8)!
        let decoded = try? JSONDecoder().decode(Track.self, from: legacyJSON)
        assert(decoded != nil && decoded?.artistId == nil && decoded?.artists.isEmpty == true, "Legacy Track JSON without artistId must decode")

        print("[ArtistResolutionTest] PASS: Axix vs AXIS (\(axixNorm) != \(axisNorm)), similar English, Nepali (\(nepaliA)), two-artist refs (\(refs.count)), legacy Track decode")
    }
    #endif

    private static func extractColumnRunObjects(_ column: [String: Any]) -> [[String: Any]] {
        guard let itemRenderer = column["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any]
                ?? column["musicResponsiveListItemFixedColumnRenderer"] as? [String: Any],
              let textObj = itemRenderer["text"] as? [String: Any],
              let runs = textObj["runs"] as? [[String: Any]] else {
            return []
        }
        return runs
    }

    private static func extractArtistRefs(from runs: [[String: Any]]) -> [TrackArtistRef] {
        var refs: [TrackArtistRef] = []
        for run in runs {
            guard let text = run["text"] as? String else { continue }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed != "•", trimmed != "·", trimmed != "&", trimmed != "," else { continue }
            if let nav = run["navigationEndpoint"] as? [String: Any],
               let browse = nav["browseEndpoint"] as? [String: Any],
               let browseId = browse["browseId"] as? String,
               (browseId.hasPrefix("UC") || browseId.hasPrefix("MPLA")) {
                refs.append(TrackArtistRef(name: trimmed, id: browseId))
            }
        }
        return refs
    }

    private static func extractColumnRuns(_ column: [String: Any]) -> [String] {
        guard let itemRenderer = column["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any]
                ?? column["musicResponsiveListItemFixedColumnRenderer"] as? [String: Any],
              let textObj = itemRenderer["text"] as? [String: Any],
              let runs = textObj["runs"] as? [[String: Any]] else {
            return []
        }
        return runs.compactMap { $0["text"] as? String }
    }

    private static func parseDurationString(_ text: String) -> TimeInterval? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":").compactMap { Double($0) }
        guard parts.count == 2 || parts.count == 3 else { return nil }
        if parts.count == 2 {
            return parts[0] * 60 + parts[1]
        } else {
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        }
    }

    private static func extractVideoId(from input: String) -> String? {
        if let url = URL(string: input),
           let host = url.host?.lowercased(),
           (host.contains("youtube.com") || host.contains("youtu.be")) {
            if host.contains("youtu.be") {
                let id = url.lastPathComponent
                if id.count == 11 { return id }
            }
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let v = comps.queryItems?.first(where: { $0.name == "v" })?.value,
               v.count == 11 {
                return v
            }
        }
        let pattern = #"^[A-Za-z0-9_-]{11}$"#
        if input.range(of: pattern, options: .regularExpression) != nil {
            return input
        }
        return nil
    }


    private static func extractRegex(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[range])
    }
}
