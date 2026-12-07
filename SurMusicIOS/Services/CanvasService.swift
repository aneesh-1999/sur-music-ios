import Foundation

/// Resolves Apple Music Animated Motion Artwork (editorialVideo) for songs, albums, and artists,
/// modeled after LastWave-native's AppleMusicCanvas.kt.
actor CanvasService {
    static let shared = CanvasService()

    struct CanvasAsset: Sendable {
        let primaryURL: URL
        let wideURL: URL?
        let title: String?
        let artist: String?
    }

    private static let catalogBase = "https://amp-api.music.apple.com/v1/catalog"
    private static let playerEntryURL = "https://music.apple.com/us/new"
    private static let browseFallbackURL = "https://music.apple.com/us/browse"
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: config)
    }()

    private var activeBearer: String?
    private var bearerExpiry: Date = .distantPast
    private var nextTokenRetryAfter: Date = .distantPast
    private var songCache: [String: CanvasAsset?] = [:]
    private var artistCache: [String: CanvasAsset?] = [:]

    private var storefront: String {
        "us"
    }

    func fetchSongCanvas(title: String, artist: String, album: String?) async -> CanvasAsset? {
        let cleanTitle = Self.cleanText(title)
        let cleanArtist = Self.cleanText(artist)
        guard !cleanTitle.isEmpty, !cleanArtist.isEmpty,
              cleanArtist.lowercased() != "unknown artist" else {
            return nil
        }

        let key = "\(cleanArtist.lowercased())|\(cleanTitle.lowercased())|\(album?.lowercased() ?? "")"
        if let cached = songCache[key] {
            return cached
        }

        guard let jwt = await resolveToken() else {
            return nil
        }

        let term = cleanTitle.localizedCaseInsensitiveContains(cleanArtist)
            ? cleanTitle
            : "\(cleanArtist) \(cleanTitle)"

        guard let hits = await queryCatalog(jwt: jwt, term: term, type: "songs", limit: 10, include: "albums") else {
            songCache[key] = nil
            return nil
        }

        let scored = hits.compactMap { node -> (score: Int, node: [String: Any])? in
            guard let score = Self.scoreSongCandidate(node, wantedTitle: cleanTitle, wantedArtist: cleanArtist, wantedAlbum: album) else {
                return nil
            }
            return (score, node)
        }
        .sorted { $0.score > $1.score }

        for entry in scored where entry.score >= 12 {
            let attrs = entry.node["attributes"] as? [String: Any]
            if let edVideo = attrs?["editorialVideo"] as? [String: Any],
               let asset = Self.extractCanvasAsset(
                from: edVideo,
                preferWide: false,
                title: attrs?["name"] as? String,
                artist: attrs?["artistName"] as? String
               ) {
                songCache[key] = asset
                return asset
            }

            if let albumId = Self.extractAlbumId(from: entry.node),
               let albumAsset = await loadAlbumVideo(albumId: albumId, jwt: jwt, songTitle: attrs?["name"] as? String, songArtist: attrs?["artistName"] as? String) {
                songCache[key] = albumAsset
                return albumAsset
            }
        }

        songCache[key] = nil
        return nil
    }

    func fetchArtistCanvas(artist: String) async -> CanvasAsset? {
        let cleanArtist = Self.cleanText(artist)
        guard !cleanArtist.isEmpty, cleanArtist.lowercased() != "unknown artist" else {
            return nil
        }

        let key = cleanArtist.lowercased()
        if let cached = artistCache[key] {
            return cached
        }

        guard let jwt = await resolveToken(),
              let hits = await queryCatalog(jwt: jwt, term: cleanArtist, type: "artists", limit: 5, include: nil) else {
            artistCache[key] = nil
            return nil
        }

        let wantedNorm = Self.normalize(cleanArtist)
        for node in hits {
            guard let attrs = node["attributes"] as? [String: Any],
                  let name = attrs["name"] as? String else {
                continue
            }
            let hitNorm = Self.normalize(name)
            guard hitNorm == wantedNorm || hitNorm.contains(wantedNorm) || wantedNorm.contains(hitNorm) else {
                continue
            }

            if let edVideo = attrs["editorialVideo"] as? [String: Any],
               let asset = Self.extractCanvasAsset(from: edVideo, preferWide: true, title: name, artist: name) {
                artistCache[key] = asset
                return asset
            }

            if let artistId = node["id"] as? String,
               let detailAsset = await loadArtistVideo(artistId: artistId, jwt: jwt, artistName: name) {
                artistCache[key] = detailAsset
                return detailAsset
            }
        }

        artistCache[key] = nil
        return nil
    }

    // MARK: - Apple Music Web Catalog Queries

    private func queryCatalog(
        jwt: String,
        term: String,
        type: String,
        limit: Int,
        include: String?
    ) async -> [[String: Any]]? {
        var comps = URLComponents(string: "\(Self.catalogBase)/\(storefront)/search")
        var items = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "types", value: type),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "extend", value: "editorialVideo")
        ]
        if let include {
            items.append(URLQueryItem(name: "include", value: include))
        }
        comps?.queryItems = items
        guard let url = comps?.url,
              let json = await authorizedJSON(url: url, jwt: jwt) else {
            return nil
        }
        let results = json["results"] as? [String: Any]
        let typed = results?[type] as? [String: Any]
        return typed?["data"] as? [[String: Any]]
    }

    private func loadAlbumVideo(
        albumId: String,
        jwt: String,
        songTitle: String?,
        songArtist: String?
    ) async -> CanvasAsset? {
        var comps = URLComponents(string: "\(Self.catalogBase)/\(storefront)/albums/\(albumId)")
        comps?.queryItems = [URLQueryItem(name: "extend", value: "editorialVideo")]
        guard let url = comps?.url,
              let json = await authorizedJSON(url: url, jwt: jwt),
              let dataArr = json["data"] as? [[String: Any]],
              let attrs = dataArr.first?["attributes"] as? [String: Any],
              let edVideo = attrs["editorialVideo"] as? [String: Any] else {
            return nil
        }
        let albumName = (attrs["name"] as? String) ?? ""
        guard !Self.looksLikeCompilation(albumName) else { return nil }
        return Self.extractCanvasAsset(
            from: edVideo,
            preferWide: false,
            title: songTitle,
            artist: songArtist ?? (attrs["artistName"] as? String)
        )
    }

    private func loadArtistVideo(
        artistId: String,
        jwt: String,
        artistName: String
    ) async -> CanvasAsset? {
        var comps = URLComponents(string: "\(Self.catalogBase)/\(storefront)/artists/\(artistId)")
        comps?.queryItems = [
            URLQueryItem(name: "include", value: "albums"),
            URLQueryItem(name: "extend", value: "editorialVideo")
        ]
        guard let url = comps?.url,
              let json = await authorizedJSON(url: url, jwt: jwt),
              let dataArr = json["data"] as? [[String: Any]],
              let artistNode = dataArr.first else {
            return nil
        }

        if let attrs = artistNode["attributes"] as? [String: Any],
           let edVideo = attrs["editorialVideo"] as? [String: Any],
           let asset = Self.extractCanvasAsset(from: edVideo, preferWide: true, title: artistName, artist: artistName) {
            return asset
        }

        if let rels = artistNode["relationships"] as? [String: Any],
           let albums = rels["albums"] as? [String: Any],
           let albumList = albums["data"] as? [[String: Any]] {
            for albumNode in albumList {
                guard let attrs = albumNode["attributes"] as? [String: Any],
                      let albumName = attrs["name"] as? String,
                      !Self.looksLikeCompilation(albumName),
                      let edVideo = attrs["editorialVideo"] as? [String: Any],
                      let asset = Self.extractCanvasAsset(from: edVideo, preferWide: true, title: artistName, artist: artistName) else {
                    continue
                }
                return asset
            }
        }
        return nil
    }

    private func authorizedJSON(url: URL, jwt: String) async -> [String: Any]? {
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("Bearer \(jwt)", forHTTPHeaderField: "Authorization")
        req.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
        req.setValue("https://music.apple.com/", forHTTPHeaderField: "Referer")
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse else {
            return nil
        }
        if http.statusCode == 401 {
            if activeBearer == jwt {
                activeBearer = nil
                bearerExpiry = .distantPast
            }
            return nil
        }
        guard (200...299).contains(http.statusCode) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    // MARK: - Token Scraping (Apple Music Web Player)

    private func resolveToken() async -> String? {
        let now = Date()
        if let activeBearer, now < bearerExpiry.addingTimeInterval(-60) {
            return activeBearer
        }
        if now < nextTokenRetryAfter {
            return nil
        }

        var fetchedHtml = await fetchText(urlString: Self.playerEntryURL)
        if fetchedHtml == nil {
            fetchedHtml = await fetchText(urlString: Self.browseFallbackURL)
        }
        guard let html = fetchedHtml else {
            nextTokenRetryAfter = now.addingTimeInterval(300)
            return nil
        }

        let scriptPattern = #"/assets/(?:index|app)(?:-legacy)?[~-][A-Za-z0-9_-]+\.js"#
        let scriptPaths = Self.matches(pattern: scriptPattern, in: html)

        let jwtPattern = #"ey[A-Za-z0-9_-]+\.ey[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+"#
        for path in scriptPaths {
            guard let js = await fetchText(urlString: "https://music.apple.com\(path)") else { continue }
            let tokens = Self.matches(pattern: jwtPattern, in: js)
            for jwt in tokens {
                if let exp = Self.jwtExpiry(jwt), exp > now, Self.isWebPlayerJWT(jwt) {
                    activeBearer = jwt
                    bearerExpiry = exp
                    return jwt
                }
            }
            if let fallback = tokens.first(where: { (Self.jwtExpiry($0) ?? .distantPast) > now }),
               let exp = Self.jwtExpiry(fallback) {
                activeBearer = fallback
                bearerExpiry = exp
                return fallback
            }
        }

        nextTokenRetryAfter = now.addingTimeInterval(600)
        return nil
    }

    private func fetchText(urlString: String) async -> String? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Parsing & Scoring Helpers

    private static func extractCanvasAsset(
        from videoNode: [String: Any],
        preferWide: Bool,
        title: String?,
        artist: String?
    ) -> CanvasAsset? {
        func pickURL(_ key: String) -> URL? {
            guard let obj = videoNode[key] as? [String: Any] else { return nil }
            let raw = (obj["video"] as? String)
                ?? (obj["videoUrl"] as? String)
                ?? (obj["hlsUrl"] as? String)
                ?? (obj["url"] as? String)
            guard let raw, !raw.isEmpty else { return nil }
            return URL(string: raw)
        }

        let square = pickURL("motionDetailSquare")
            ?? pickURL("motionSquareVideo1x1")
            ?? pickURL("motionArtistSquare1x1")
            ?? pickURL("motionArtistSquare")
        let wide = pickURL("motionWideVideo")
            ?? pickURL("motionWideVideo16x9")
            ?? pickURL("motionDetailWide")
            ?? pickURL("motionArtistWide16x9")
            ?? pickURL("motionArtistWide")
            ?? pickURL("motionArtistFullscreen16x9")
        let tall = pickURL("motionDetailTall")
            ?? pickURL("motionTallVideo3x4")
            ?? pickURL("motionArtistTall")
            ?? pickURL("motionArtistFullscreen")
        let raw = pickURL("motionDetailRaw")
        let anyOther = videoNode.keys.compactMap { pickURL($0) }.first

        let primary = preferWide
            ? (wide ?? square ?? tall ?? raw ?? anyOther)
            : (square ?? raw ?? tall ?? wide ?? anyOther)
        guard let primary else { return nil }

        return CanvasAsset(primaryURL: primary, wideURL: wide ?? tall, title: title, artist: artist)
    }

    private static func extractAlbumId(from songNode: [String: Any]) -> String? {
        if let rels = songNode["relationships"] as? [String: Any],
           let albums = rels["albums"] as? [String: Any],
           let data = albums["data"] as? [[String: Any]],
           let id = data.first?["id"] as? String,
           !id.hasPrefix("pl.") {
            return id
        }
        if let attrs = songNode["attributes"] as? [String: Any],
           let urlStr = attrs["url"] as? String,
           let range = urlStr.range(of: "/album/") {
            let after = urlStr[range.upperBound...].split(separator: "?").first ?? ""
            if let last = after.split(separator: "/").last, last.allSatisfy(\.isNumber) {
                return String(last)
            }
        }
        return nil
    }

    private static func scoreSongCandidate(
        _ node: [String: Any],
        wantedTitle: String,
        wantedArtist: String,
        wantedAlbum: String?
    ) -> Int? {
        guard let attrs = node["attributes"] as? [String: Any] else { return nil }
        let hitTitle = (attrs["name"] as? String) ?? ""
        let hitArtist = (attrs["artistName"] as? String) ?? ""
        let hitAlbum = (attrs["albumName"] as? String) ?? ""

        if looksLikeCompilation(hitTitle) || looksLikeCompilation(hitAlbum) { return nil }

        let normWantedArtist = normalize(wantedArtist)
        let normHitArtist = normalize(hitArtist)
        guard !normWantedArtist.isEmpty,
              normHitArtist.contains(normWantedArtist) || normWantedArtist.contains(normHitArtist) else {
            return nil
        }

        var points = 10
        let normWantedTitle = normalize(wantedTitle)
        let normHitTitle = normalize(hitTitle)
        if normHitTitle == normWantedTitle {
            points += 15
        } else if normHitTitle.contains(normWantedTitle) || normWantedTitle.contains(normHitTitle) {
            points += 7
        } else {
            points -= 10
        }

        if let wantedAlbum, !wantedAlbum.isEmpty, !hitAlbum.isEmpty {
            let nw = normalize(wantedAlbum)
            let nh = normalize(hitAlbum)
            if nh == nw { points += 15 }
            else if nh.contains(nw) || nw.contains(nh) { points += 8 }
        }
        return points
    }

    private static func looksLikeCompilation(_ text: String) -> Bool {
        let lower = text.lowercased()
        return ["playlist", "set list", "essentials", "dj mix", "apple music", "today's hits"].contains { lower.contains($0) }
    }

    private static func cleanText(_ text: String) -> String {
        text.replacingOccurrences(of: #"\([^)]*\)|\[[^\]]*\]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func matches(pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        var seen = Set<String>()
        var out: [String] = []
        for match in regex.matches(in: text, range: range) {
            if let r = Range(match.range, in: text) {
                let s = String(text[r])
                if seen.insert(s).inserted {
                    out.append(s)
                }
            }
        }
        return out
    }

    private static func jwtExpiry(_ jwt: String) -> Date? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2,
              let data = base64URLDecode(String(parts[1])),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let exp = json["exp"] as? TimeInterval else {
            return nil
        }
        return Date(timeIntervalSince1970: exp)
    }

    private static func isWebPlayerJWT(_ jwt: String) -> Bool {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return false }
        let header = base64URLDecode(String(parts[0])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let payload = base64URLDecode(String(parts[1])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        return header.contains("WebPlayKid") || payload.contains("AMPWebPlay")
    }

    private static func base64URLDecode(_ str: String) -> Data? {
        var b64 = str.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        return Data(base64Encoded: b64)
    }
}
