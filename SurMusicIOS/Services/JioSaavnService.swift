import Foundation
import CommonCrypto

/// Native JioSaavn 320 kbps playback source (ported from LastWave-Desktop / LastWave-Native).
/// Resolves a track's title/artist against JioSaavn's catalog, scores candidates, decrypts the
/// DES-ECB CDN URL, and selects the 320 kbps rendition when available.
actor JioSaavnService {
    static let shared = JioSaavnService()

    private let baseURL = "https://www.jiosaavn.com/api.php"
    private let desKey = Data("38346591".utf8)
    private let minMatchScore: Double = 72.0
    private let confidentMatchScore: Double = 95.0

    private let versionTerms: [String] = [
        "live", "remix", "cover", "karaoke", "instrumental",
        "slowed", "reverb", "sped", "nightcore", "8d",
        "lofi", "lo fi", "tribute", "version", "female",
        "male", "gender swap", "female version", "male version",
        "mashup", "acoustic", "remastered", "radio edit", "extended"
    ]

    private let headers: [String: String] = [
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36",
        "Accept": "application/json",
        "Accept-Language": "en-IN,en;q=0.9",
        "X-Requested-With": "XMLHttpRequest",
        "Referer": "https://www.jiosaavn.com/",
        "Origin": "https://www.jiosaavn.com",
        "Cookie": "explicit_content=1"
    ]

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 5.0
        cfg.timeoutIntervalForResource = 7.0
        return URLSession(configuration: cfg)
    }()

    enum CachedLookup: Sendable {
        case hit((url: URL, headers: [String: String]))
        case miss
        case none
    }

    private var cache: [String: (url: URL, headers: [String: String])] = [:]
    private var missCache: [String: Date] = [:]
    private let missTTL: TimeInterval = 300

    func cachedLookup(title: String, artist: String) -> CachedLookup {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !cleanArtist.isEmpty else { return .miss }
        let cacheKey = "\(norm(cleanTitle))|\(norm(cleanArtist))"
        if let hit = cache[cacheKey] {
            return .hit(hit)
        }
        if let expiry = missCache[cacheKey] {
            if expiry > Date() {
                return .miss
            }
            missCache.removeValue(forKey: cacheKey)
        }
        return .none
    }

    func resolveStream(
        title: String,
        artist: String,
        album: String = "",
        expectedDuration: TimeInterval = 0
    ) async -> (url: URL, headers: [String: String])? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !cleanArtist.isEmpty else { return nil }

        let cacheKey = "\(norm(cleanTitle))|\(norm(cleanArtist))"
        if let hit = cache[cacheKey] {
            return hit
        }
        if let expiry = missCache[cacheKey], expiry > Date() {
            return nil
        }

        let expectedSecs = expectedDuration > 0 ? Int(expectedDuration.rounded()) : nil

        let primary = await searchSongs(query: "\(cleanTitle) \(cleanArtist)")
        var candidate = bestCandidate(
            from: primary,
            title: cleanTitle,
            artist: cleanArtist,
            album: album,
            expectedSecs: expectedSecs
        )

        if candidate == nil || (candidate?.score ?? 0) < confidentMatchScore {
            let titleOnly = await searchSongs(query: cleanTitle)
            let combined = primary + titleOnly
            if let better = bestCandidate(
                from: combined,
                title: cleanTitle,
                artist: cleanArtist,
                album: album,
                expectedSecs: expectedSecs
            ) {
                candidate = better
            }
        }

        guard let match = candidate else {
            if !Task.isCancelled {
                missCache[cacheKey] = Date().addingTimeInterval(missTTL)
            }
            return nil
        }
        let details = await fetchSongDetails(songID: match.id) ?? match.song

        let encrypted = infoValue(in: details, key: "encrypted_media_url")
        let direct = infoValue(in: details, key: "media_url")

        let rawURLString: String?
        if encrypted.hasPrefix("http") {
            rawURLString = encrypted.replacingOccurrences(of: "http://", with: "https://")
        } else if !encrypted.isEmpty {
            rawURLString = decryptMediaURL(encrypted)
        } else if direct.hasPrefix("http") {
            rawURLString = direct.replacingOccurrences(of: "http://", with: "https://")
        } else {
            rawURLString = nil
        }

        guard let rawURL = rawURLString else {
            if !Task.isCancelled {
                missCache[cacheKey] = Date().addingTimeInterval(missTTL)
            }
            return nil
        }
        let supports320 = infoValue(in: details, key: "320kbps").caseInsensitiveCompare("true") == .orderedSame
        guard let finalURL = selectRendition(from: rawURL, supports320: supports320) else {
            if !Task.isCancelled {
                missCache[cacheKey] = Date().addingTimeInterval(missTTL)
            }
            return nil
        }

        let result = (url: finalURL, headers: headers)
        missCache.removeValue(forKey: cacheKey)
        cache[cacheKey] = result
        return result
    }

    // MARK: - Network

    private func requestJSON(urlString: String) async -> Any? {
        guard let url = URL(string: urlString) else { return nil }
        for attempt in 0..<2 {
            var req = URLRequest(url: url)
            for (k, v) in headers {
                req.setValue(v, forHTTPHeaderField: k)
            }
            do {
                let (data, resp) = try await session.data(for: req)
                if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                    return try? JSONSerialization.jsonObject(with: data)
                }
                if let http = resp as? HTTPURLResponse,
                   attempt == 0 && (http.statusCode == 408 || http.statusCode == 429 || http.statusCode >= 500) {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    continue
                }
                return nil
            } catch {
                if attempt == 0 {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    continue
                }
                return nil
            }
        }
        return nil
    }

    private func searchSongs(query: String) async -> [[String: Any]] {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return []
        }
        let url = "\(baseURL)?__call=search.getResults&_format=json&_marker=0&api_version=4&ctx=wap6dot0&q=\(encoded)&p=1&n=40"
        guard let root = await requestJSON(urlString: url) as? [String: Any] else {
            return []
        }
        if let arr = root["results"] as? [[String: Any]] {
            return arr
        }
        if let nested = root["results"] as? [String: Any], let arr = nested["results"] as? [[String: Any]] {
            return arr
        }
        if let arr = root["songs"] as? [[String: Any]] {
            return arr
        }
        return []
    }

    private func fetchSongDetails(songID: String) async -> [String: Any]? {
        guard let encoded = songID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }
        let url = "\(baseURL)?__call=song.getDetails&_format=json&_marker=0&api_version=4&ctx=android&pids=\(encoded)"
        guard let root = await requestJSON(urlString: url) as? [String: Any] else {
            return nil
        }
        if let arr = root["songs"] as? [[String: Any]], let first = arr.first {
            return first
        }
        if let dict = root["songs"] as? [String: Any] {
            if let direct = dict[songID] as? [String: Any] { return direct }
            if dict.count == 1, let only = dict.values.first as? [String: Any] { return only }
        }
        if let direct = root[songID] as? [String: Any] {
            return direct
        }
        for value in root.values {
            if let obj = value as? [String: Any],
               obj["more_info"] != nil || obj["encrypted_media_url"] != nil {
                return obj
            }
        }
        return root["more_info"] != nil ? root : nil
    }

    // MARK: - Scoring

    private struct Candidate {
        let id: String
        let song: [String: Any]
        let score: Double
    }

    private func bestCandidate(
        from list: [[String: Any]],
        title: String,
        artist: String,
        album: String,
        expectedSecs: Int?
    ) -> Candidate? {
        var seen = Set<String>()
        var best: Candidate?
        for song in list {
            let id = stringValue(in: song, key: "id")
            guard !id.isEmpty, seen.insert(id).inserted else { continue }
            guard let scored = scoreCandidate(song, title: title, artist: artist, album: album, expectedSecs: expectedSecs) else {
                continue
            }
            if best == nil || scored.score > best!.score {
                best = scored
            }
        }
        return best
    }

    private func scoreCandidate(
        _ song: [String: Any],
        title: String,
        artist: String,
        album: String,
        expectedSecs: Int?
    ) -> Candidate? {
        let id = stringValue(in: song, key: "id")
        guard !id.isEmpty else { return nil }

        var names: [String] = []
        if let more = song["more_info"] as? [String: Any],
           let artistMap = more["artistMap"] as? [String: Any] {
            for key in ["primary_artists", "featured_artists"] {
                if let arr = artistMap[key] as? [[String: Any]] {
                    for entry in arr {
                        let n = stringValue(in: entry, key: "name")
                        if !n.isEmpty { names.append(decodeHTML(n)) }
                    }
                }
            }
        }
        for raw in [
            infoValue(in: song, key: "singers"),
            infoValue(in: song, key: "primary_artists"),
            stringValue(in: song, key: "subtitle"),
            stringValue(in: song, key: "artist")
        ] where !raw.isEmpty {
            names.append(decodeHTML(raw))
        }

        var uniqueNames: [String] = []
        var seenNames = Set<String>()
        for n in names where seenNames.insert(n).inserted {
            uniqueNames.append(n)
        }

        let candSecs = Int(infoValue(in: song, key: "duration"))
        guard let score = scoreMatch(
            wantedTitle: title,
            wantedArtist: artist,
            candTitle: decodeHTML(stringValue(in: song, key: "title")),
            candArtist: uniqueNames.joined(separator: ", "),
            candAlbum: decodeHTML(infoValue(in: song, key: "album")),
            expectedAlbum: album,
            expectedSecs: expectedSecs,
            candSecs: candSecs
        ) else {
            return nil
        }
        return Candidate(id: id, song: song, score: score)
    }

    private func scoreMatch(
        wantedTitle: String,
        wantedArtist: String,
        candTitle: String,
        candArtist: String,
        candAlbum: String,
        expectedAlbum: String,
        expectedSecs: Int?,
        candSecs: Int?
    ) -> Double? {
        let cleanedWantedTitle = stripYouTubeNoise(wantedTitle)
        let normWantedTitle = norm(cleanedWantedTitle)
        let normWantedArtist = norm(stripArtistNoise(wantedArtist))

        let title = norm(stripYouTubeNoise(candTitle))
        let artist = norm(candArtist)
        let album = norm(candAlbum)
        guard !normWantedTitle.isEmpty, !normWantedArtist.isEmpty, !title.isEmpty, !artist.isEmpty else {
            return nil
        }

        // Strict version-term parity: never swap studio <-> remix/live/cover/lofi/slowed
        let requestedFull = norm("\(wantedTitle) \(expectedAlbum)")
        let candidateFull = norm("\(candTitle) \(candAlbum)")
        for term in versionTerms {
            let candHas = hasTerm(candidateFull, term)
            let reqHas = hasTerm(requestedFull, term)
            if candHas != reqHas {
                return nil
            }
        }

        // 1. Strict Title Verification (word-exact)
        let wantedTitleWords = wordsAllowingShort(normWantedTitle)
        let candTitleWords = Set(wordsAllowingShort(title))
        guard !wantedTitleWords.isEmpty, !candTitleWords.isEmpty else { return nil }

        let titleHits = wantedTitleWords.filter { candTitleWords.contains($0) }.count
        let titleRecall = Double(titleHits) / Double(wantedTitleWords.count)
        let titlePrecision = Double(titleHits) / Double(candTitleWords.count)
        let exactTitle = (title == normWantedTitle)

        if !exactTitle {
            // Require >= 75% of requested title words (100% for 1-2 word titles) AND >= 60% precision
            let minRecall = wantedTitleWords.count <= 2 ? 1.0 : 0.75
            if titleRecall < minRecall || titlePrecision < 0.60 {
                return nil
            }
        }

        // 2. Strict Artist Verification (word-exact)
        let wantedArtistWords = wordsAllowingShort(normWantedArtist)
        let candArtistWords = Set(wordsAllowingShort(artist))
        guard !wantedArtistWords.isEmpty, !candArtistWords.isEmpty else { return nil }

        let artistHits = wantedArtistWords.filter { candArtistWords.contains($0) }.count
        let artistRecall = Double(artistHits) / Double(wantedArtistWords.count)
        if artistHits == 0 || artistRecall < 0.50 {
            return nil
        }

        // 3. Strict Duration Verification (±18s max)
        var durationBonus = 0.0
        if let e = expectedSecs, let c = candSecs, e > 0, c > 0 {
            let diff = abs(e - c)
            if diff > 18 {
                return nil
            } else if diff <= 4 {
                durationBonus = 15.0
            } else if diff <= 10 {
                durationBonus = 6.0
            } else {
                durationBonus = -5.0
            }
        }

        var score = (titleRecall * 45.0) + (titlePrecision * 20.0) + (artistRecall * 30.0) + durationBonus
        if exactTitle { score += 35.0 }
        if artist.contains(normWantedArtist) || normWantedArtist.contains(artist) { score += 18.0 }

        if !expectedAlbum.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !album.isEmpty {
            let expected = norm(expectedAlbum)
            if album == expected {
                score += 12.0
            } else if album.contains(expected) || expected.contains(album) {
                score += 6.0
            }
        }

        return score >= minMatchScore ? score : nil
    }

    private func stripYouTubeNoise(_ raw: String) -> String {
        var s = raw
        let bracketPatterns = [
            #"\((?:official|music|lyric|lyrics|audio|video|hd|4k|visualizer|full\s*song|full\s*video)[^)]*\)"#,
            #"\[(?:official|music|lyric|lyrics|audio|video|hd|4k|visualizer|full\s*song|full\s*video)[^\]]*\]"#,
            #"(?i)\s+(?:ft\.?|feat\.?|featuring)\s+.*$"#
        ]
        for pattern in bracketPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(s.startIndex..<s.endIndex, in: s)
                s = regex.stringByReplacingMatches(in: s, range: range, withTemplate: "")
            }
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func stripArtistNoise(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: " - Topic", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "VEVO", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Official", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func wordsAllowingShort(_ normed: String) -> [String] {
        let stop: Set<String> = ["the", "a", "an", "and", "of", "in", "on", "to", "for", "with", "by", "from"]
        let all = normed.split(whereSeparator: \.isWhitespace).map(String.init)
        let filtered = all.filter { !stop.contains($0) }
        return filtered.isEmpty ? all : filtered
    }

    // MARK: - DES-ECB Decryption & 320 kbps URL Upgrade

    private func decryptMediaURL(_ encrypted: String) -> String? {
        let cleaned = encrypted.filter { !$0.isWhitespace }
        guard let cipherData = Data(base64Encoded: cleaned),
              !cipherData.isEmpty,
              cipherData.count % kCCBlockSizeDES == 0 else {
            return nil
        }

        var outBuffer = [UInt8](repeating: 0, count: cipherData.count + kCCBlockSizeDES)
        var outLength: size_t = 0

        let status = desKey.withUnsafeBytes { keyBytes in
            cipherData.withUnsafeBytes { dataBytes in
                CCCrypt(
                    CCOperation(kCCDecrypt),
                    CCAlgorithm(kCCAlgorithmDES),
                    CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                    keyBytes.baseAddress,
                    kCCKeySizeDES,
                    nil,
                    dataBytes.baseAddress,
                    cipherData.count,
                    &outBuffer,
                    outBuffer.count,
                    &outLength
                )
            }
        }

        guard status == kCCSuccess else { return nil }
        let decryptedData = Data(outBuffer.prefix(outLength))
        guard let decoded = String(data: decryptedData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) else {
            return nil
        }
        return decoded.replacingOccurrences(of: "http://", with: "https://")
    }

    private func selectRendition(from rawURL: String, supports320: Bool) -> URL? {
        guard let parsed = URL(string: rawURL),
              parsed.scheme?.lowercased() == "https",
              let host = parsed.host?.lowercased(),
              host.hasSuffix(".saavncdn.com") else {
            return nil
        }
        guard supports320 else { return parsed }

        let pattern = #"_(48|96|160|320)\.(mp4|aac|mp3)([?#]|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return parsed
        }
        let range = NSRange(rawURL.startIndex..<rawURL.endIndex, in: rawURL)
        guard let match = regex.firstMatch(in: rawURL, range: range),
              let extRange = Range(match.range(at: 2), in: rawURL),
              let tailRange = Range(match.range(at: 3), in: rawURL),
              let fullRange = Range(match.range, in: rawURL) else {
            return parsed
        }

        let upgraded = rawURL.replacingCharacters(
            in: fullRange,
            with: "_320.\(rawURL[extRange])\(rawURL[tailRange])"
        )
        return URL(string: upgraded) ?? parsed
    }

    // MARK: - Helpers

    private func stringValue(in dict: [String: Any], key: String) -> String {
        if let str = dict[key] as? String { return str }
        if let num = dict[key] as? NSNumber { return num.stringValue }
        return ""
    }

    private func infoValue(in song: [String: Any], key: String) -> String {
        if let more = song["more_info"] as? [String: Any] {
            let val = stringValue(in: more, key: key)
            if !val.isEmpty { return val }
        }
        return stringValue(in: song, key: key)
    }

    private func decodeHTML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }

    private func norm(_ raw: String) -> String {
        let folded = raw
            .decomposedStringWithCanonicalMapping
            .unicodeScalars
            .filter { !$0.properties.isDiacritic }
            .map(Character.init)
        let cleaned = String(folded)
            .lowercased()
            .replacingOccurrences(of: "&", with: " and ")
            .map { ($0.isLetter || $0.isNumber) ? $0 : " " }
        return String(cleaned)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private func words(_ normed: String) -> [String] {
        normed.split(separator: " ").map(String.init).filter { $0.count > 1 }
    }

    private func hasTerm(_ text: String, _ term: String) -> Bool {
        " \(text) ".contains(" \(norm(term)) ")
    }
}
