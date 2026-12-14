import Foundation
import CryptoKit
import Observation
import SwiftUI
import WebKit

/// Optional user opt-in YouTube Music sign-in stored exclusively in Apple Keychain.
/// Never stores session cookies in UserDefaults.
@MainActor
@Observable
final class YouTubeAuthService {
    static let shared = YouTubeAuthService()

    private enum KeychainAccounts {
        static let ytCookie = "surmusic.ios.yt.cookie"
        static let ytSapisid = "surmusic.ios.yt.sapisid"
    }

    var isSignedIn: Bool = false
    var isSyncing: Bool = false
    var statusMessage: String?

    private var cookieHeader: String = ""
    private var sapisid: String = ""

    private init() {
        let savedCookie = KeychainStore.load(account: KeychainAccounts.ytCookie) ?? ""
        let savedSapisid = KeychainStore.load(account: KeychainAccounts.ytSapisid) ?? ""
        self.cookieHeader = savedCookie
        self.sapisid = savedSapisid
        self.isSignedIn = !savedCookie.isEmpty && !savedSapisid.isEmpty

        let initialCookie = isSignedIn ? savedCookie : nil
        let initialSapisid = isSignedIn ? savedSapisid : nil
        Task {
            await LastWaveOnlineService.shared.updateYouTubeAuth(cookie: initialCookie, sapisid: initialSapisid)
        }
    }

    @discardableResult
    func completeSignIn(cookies: [HTTPCookie]) -> Bool {
        let ytCookies = cookies.filter {
            $0.domain.contains("youtube.com") || $0.domain.contains("google.com")
        }
        guard let sapisidCookie = ytCookies.first(where: { $0.name == "SAPISID" || $0.name == "__Secure-3PAPISID" }),
              !sapisidCookie.value.isEmpty else {
            return false
        }

        let header = ytCookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        cookieHeader = header
        sapisid = sapisidCookie.value
        isSignedIn = true

        KeychainStore.save(header, account: KeychainAccounts.ytCookie)
        KeychainStore.save(sapisidCookie.value, account: KeychainAccounts.ytSapisid)
        statusMessage = "Signed in to YouTube Music (stored in Keychain)."

        Task {
            await LastWaveOnlineService.shared.updateYouTubeAuth(cookie: header, sapisid: sapisidCookie.value)
        }
        return true
    }

    func signOut() {
        cookieHeader = ""
        sapisid = ""
        isSignedIn = false
        KeychainStore.delete(account: KeychainAccounts.ytCookie)
        KeychainStore.delete(account: KeychainAccounts.ytSapisid)
        statusMessage = "Signed out of YouTube Music."

        Task {
            await LastWaveOnlineService.shared.updateYouTubeAuth(cookie: nil, sapisid: nil)
        }
    }

    // MARK: - YouTube Music Library, Liked Songs & History Sync (Opt-in)

    func syncYouTubeMusic(into library: MusicLibraryStore) async {
        guard isSignedIn, !cookieHeader.isEmpty, !sapisid.isEmpty else {
            statusMessage = "Sign in to YouTube Music first."
            return
        }

        isSyncing = true
        statusMessage = "Syncing YouTube Music library..."
        defer { isSyncing = false }

        var importedTracksCount = 0
        if let likedTracks = await fetchYouTubeMusicBrowseTracks(browseId: "FEmusic_liked_videos") {
            for t in likedTracks {
                _ = library.addOnlineTrack(t, favorite: true)
            }
            importedTracksCount += mergePlaylist(name: "YouTube Music Liked Songs", tracks: likedTracks, into: library)
        }

        if let historyTracks = await fetchYouTubeMusicBrowseTracks(browseId: "FEmusic_history") {
            for t in historyTracks.prefix(30).reversed() {
                let stored = library.addOnlineTrack(t)
                library.recordPlayback(of: stored)
            }
        }

        if let playlists = await fetchYouTubeMusicPlaylists() {
            for pl in playlists.prefix(8) {
                if let tracks = await fetchYouTubeMusicBrowseTracks(browseId: pl.browseId), !tracks.isEmpty {
                    importedTracksCount += mergePlaylist(name: pl.title, tracks: tracks, into: library)
                }
            }
        }

        statusMessage = importedTracksCount > 0
            ? "Synced \(importedTracksCount) tracks from YouTube Music."
            : "YouTube Music library is up to date."
    }

    private func mergePlaylist(name: String, tracks: [Track], into library: MusicLibraryStore) -> Int {
        guard !tracks.isEmpty else { return 0 }
        let targetPlaylist: Playlist
        if let existing = library.playlists.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            targetPlaylist = existing
        } else {
            targetPlaylist = library.createPlaylist(name: name)
        }
        let existingKeys = Set(library.tracks(in: targetPlaylist).map { $0.videoId ?? $0.title.lowercased() })
        var added = 0
        for track in tracks {
            let key = track.videoId ?? track.title.lowercased()
            if !existingKeys.contains(key) {
                let stored = library.addOnlineTrack(track)
                library.addTrack(stored.id, toPlaylist: targetPlaylist.id)
                added += 1
            }
        }
        return added
    }

    private func sapisidAuthHeader() -> String {
        let ts = Int(Date().timeIntervalSince1970)
        let input = "\(ts) \(sapisid) https://music.youtube.com"
        let digest = Insecure.SHA1.hash(data: Data(input.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(ts)_\(hex)"
    }

    private func postYouTubeAuthJSON(url: URL, body: [String: Any]) async throws -> [String: Any]? {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        req.setValue("https://music.youtube.com/", forHTTPHeaderField: "Referer")
        req.setValue(sapisidAuthHeader(), forHTTPHeaderField: "Authorization")
        req.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        req.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return nil
        }
        return try JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private func fetchYouTubeMusicBrowseTracks(browseId: String) async -> [Track]? {
        guard let url = URL(string: "https://music.youtube.com/youtubei/v1/browse?prettyPrint=false") else { return nil }
        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20260101.01.00"
                ]
            ],
            "browseId": browseId
        ]
        guard let root = try? await postYouTubeAuthJSON(url: url, body: body) else { return nil }
        return extractTracksRecursively(from: root)
    }

    private func fetchYouTubeMusicPlaylists() async -> [(title: String, browseId: String)]? {
        guard let url = URL(string: "https://music.youtube.com/youtubei/v1/browse?prettyPrint=false") else { return nil }
        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20260101.01.00"
                ]
            ],
            "browseId": "FEmusic_liked_playlists"
        ]
        guard let root = try? await postYouTubeAuthJSON(url: url, body: body) else { return nil }
        var playlists: [(String, String)] = []
        collectPlaylistsRecursively(from: root, into: &playlists)
        return playlists
    }

    private func extractTracksRecursively(from node: Any) -> [Track] {
        var found: [Track] = []
        if let dict = node as? [String: Any] {
            if let renderer = dict["musicResponsiveListItemRenderer"] as? [String: Any],
               let track = parseMusicListItem(renderer) {
                found.append(track)
            } else {
                for val in dict.values {
                    found.append(contentsOf: extractTracksRecursively(from: val))
                }
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                found.append(contentsOf: extractTracksRecursively(from: item))
            }
        }
        return found
    }

    private func parseMusicListItem(_ renderer: [String: Any]) -> Track? {
        let playlistItem = renderer["playlistItemData"] as? [String: Any]
        let overlay = renderer["overlay"] as? [String: Any]
        let playBtn = (overlay?["musicItemThumbnailOverlayRenderer"] as? [String: Any])?["content"] as? [String: Any]
        let navVideoId = ((((playBtn?["musicPlayButtonRenderer"] as? [String: Any])?["playNavigationEndpoint"] as? [String: Any])?["watchEndpoint"] as? [String: Any])?["videoId"] as? String)
        guard let videoId = (playlistItem?["videoId"] as? String) ?? navVideoId, !videoId.isEmpty else { return nil }

        let flexCols = renderer["flexColumns"] as? [[String: Any]] ?? []
        let title = firstRunText(in: flexCols.first) ?? "Unknown Track"
        let artist = (flexCols.count > 1 ? firstRunText(in: flexCols[1]) : nil) ?? "YouTube Music"
        let thumbs = (((renderer["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        let thumbURL = (thumbs?.last?["url"] as? String).flatMap(URL.init(string:))

        return Track(
            url: URL(string: "https://music.youtube.com/watch?v=\(videoId)")!,
            videoId: videoId,
            artworkURL: thumbURL,
            title: title,
            artist: artist,
            album: "YouTube Music",
            duration: 0,
            artworkData: nil
        )
    }

    private func firstRunText(in flexCol: [String: Any]?) -> String? {
        let textObj = (flexCol?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any]
        let runs = textObj?["runs"] as? [[String: Any]]
        return runs?.first?["text"] as? String
    }

    private func collectPlaylistsRecursively(from node: Any, into result: inout [(String, String)]) {
        if let dict = node as? [String: Any] {
            if let twoRow = dict["musicTwoRowItemRenderer"] as? [String: Any],
               let browseId = ((twoRow["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String,
               browseId.hasPrefix("VL"),
               let runs = (twoRow["title"] as? [String: Any])?["runs"] as? [[String: Any]],
               let title = runs.first?["text"] as? String {
                result.append((title, browseId))
            } else {
                for val in dict.values {
                    collectPlaylistsRecursively(from: val, into: &result)
                }
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                collectPlaylistsRecursively(from: item, into: &result)
            }
        }
    }
}

/// Optional sign-in sheet using an ephemeral WKWebView with clear privacy disclosure.
struct YouTubeMusicSignInSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var captured = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(Color.surAccent)
                        .font(.subheadline)
                        .padding(.top, 2)
                    Text("Optional sign-in: Your YouTube Music session cookie is stored only in Apple Keychain on this device (never UserDefaults) and sent solely to youtube.com / music.youtube.com to unlock age-restricted or Premium audio.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.secondary.opacity(0.08))

                YouTubeSignInWebView { cookies in
                    if !captured, YouTubeAuthService.shared.completeSignIn(cookies: cookies) {
                        captured = true
                        Haptics.light()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Sign in to YouTube Music")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

private struct YouTubeSignInWebView: UIViewRepresentable {
    let onCookies: ([HTTPCookie]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCookies: onCookies)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        if let url = URL(string: "https://music.youtube.com") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onCookies: ([HTTPCookie]) -> Void

        init(onCookies: @escaping ([HTTPCookie]) -> Void) {
            self.onCookies = onCookies
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                DispatchQueue.main.async {
                    self?.onCookies(cookies)
                }
            }
        }
    }
}
