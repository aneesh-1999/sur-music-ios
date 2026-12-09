import Foundation

/// Fetches and caches verified artist biographies & metadata from Wikipedia, Wikidata, and MusicBrainz.
/// Complies with Wikimedia (CC BY-SA 4.0 + User-Agent) and MusicBrainz (1 req/sec + User-Agent) policies.
actor ArtistBioService {
    static let shared = ArtistBioService()

    private static let userAgent = "SurMusicIOS/1.0 (https://github.com/aneesh-1999/sur-music-ios)"
    private static let cacheTTL: TimeInterval = 14 * 24 * 60 * 60

    private struct CachedEntry: Codable {
        let fetchedAt: Date
        let info: LastWaveOnlineService.ArtistAboutInfo?
    }

    private var memoryCache: [String: CachedEntry] = [:]
    private var inFlight: [String: Task<LastWaveOnlineService.ArtistAboutInfo?, Never>] = [:]
    private var hasLoadedDiskCache = false
    private var lastMusicBrainzRequestAt: Date = .distantPast

    private let cacheURL: URL = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return dir.appendingPathComponent("artist_about_cache_v1.json")
    }()

    func fetchAbout(
        artist: LastWaveOnlineService.OnlineArtist,
        existingAbout: LastWaveOnlineService.ArtistAboutInfo?,
        topSongs: [Track],
        albums: [LastWaveOnlineService.OnlineAlbum]
    ) async -> LastWaveOnlineService.ArtistAboutInfo? {
        // 1. If YouTube Music already supplied a bio, keep it (and enrich with disk-cached facts if any).
        if let existingAbout, let bio = existingAbout.bio, !bio.isEmpty {
            return existingAbout
        }

        loadDiskCacheIfNeeded()
        let key = cacheKey(for: artist)

        if let cached = memoryCache[key], Date().timeIntervalSince(cached.fetchedAt) < Self.cacheTTL {
            return merge(existing: existingAbout, external: cached.info)
        }

        if let running = inFlight[key] {
            let result = await running.value
            return merge(existing: existingAbout, external: result)
        }

        let task = Task<LastWaveOnlineService.ArtistAboutInfo?, Never> {
            await self.resolveExternalAbout(artist: artist, topSongs: topSongs, albums: albums)
        }
        inFlight[key] = task
        let resolved = await task.value
        inFlight[key] = nil

        memoryCache[key] = CachedEntry(fetchedAt: Date(), info: resolved)
        saveDiskCache()
        return merge(existing: existingAbout, external: resolved)
    }

    // MARK: - Resolution Pipeline (Wikipedia + Wikidata)

    private func resolveExternalAbout(
        artist: LastWaveOnlineService.OnlineArtist,
        topSongs: [Track],
        albums: [LastWaveOnlineService.OnlineAlbum]
    ) async -> LastWaveOnlineService.ArtistAboutInfo? {
        let cleanName = artist.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return nil }

        var wikiInfo: LastWaveOnlineService.ArtistAboutInfo?

        // 1. Try English Wikipedia first
        if let wiki = await searchAndVerifyWikipedia(
            query: cleanName,
            expectedName: cleanName,
            host: "en.wikipedia.org",
            topSongs: topSongs,
            albums: albums
        ) {
            wikiInfo = wiki
        } else if let wdResult = await resolveViaWikidata(
            name: cleanName,
            topSongs: topSongs,
            albums: albums
        ) {
            // 2. Wikidata (also resolves Nepali/Devanagari labels & newiki sitelinks)
            wikiInfo = wdResult
        } else if let neWiki = await searchAndVerifyWikipedia(
            query: cleanName,
            expectedName: cleanName,
            host: "ne.wikipedia.org",
            topSongs: topSongs,
            albums: albums
        ) {
            // 3. Nepali Wikipedia directly
            wikiInfo = neWiki
        }

        // 4. Optional MusicBrainz enrichment (1 req/sec limit + User-Agent)
        let mbFacts = await fetchMusicBrainzFacts(name: cleanName)
        return merge(existing: wikiInfo, external: mbFacts)
    }

    private func fetchMusicBrainzFacts(name: String) async -> LastWaveOnlineService.ArtistAboutInfo? {
        let elapsed = Date().timeIntervalSince(lastMusicBrainzRequestAt)
        if elapsed < 1.1 {
            let waitNs = UInt64((1.1 - elapsed) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: waitNs)
        }
        lastMusicBrainzRequestAt = Date()

        var comps = URLComponents(string: "https://musicbrainz.org/ws/2/artist/")!
        comps.queryItems = [
            URLQueryItem(name: "query", value: "artist:\"\(name)\""),
            URLQueryItem(name: "fmt", value: "json"),
            URLQueryItem(name: "limit", value: "5")
        ]
        guard let url = comps.url,
              let json = await getJSON(url: url),
              let artists = json["artists"] as? [[String: Any]] else {
            return nil
        }

        let normTarget = LastWaveOnlineService.normalizeArtistName(name)
        guard let match = artists.first(where: {
            let candidateName = ($0["name"] as? String) ?? ""
            return LastWaveOnlineService.normalizeArtistName(candidateName) == normTarget
        }) else {
            return nil
        }

        let artistType = (match["type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let originArea = ((match["area"] as? [String: Any])?["name"] as? String)
            ?? (match["country"] as? String)

        var activeYears: String?
        if let life = match["life-span"] as? [String: Any],
           let begin = life["begin"] as? String, !begin.isEmpty {
            let startYear = String(begin.prefix(4))
            let ended = (life["ended"] as? Bool) ?? false
            if let end = life["end"] as? String, !end.isEmpty {
                activeYears = "\(startYear)–\(end.prefix(4))"
            } else if !ended {
                activeYears = "\(startYear)–present"
            } else {
                activeYears = startYear
            }
        }

        var genres: [String] = []
        if let tags = match["tags"] as? [[String: Any]] {
            let sorted = tags.sorted { (($0["count"] as? Int) ?? 0) > (($1["count"] as? Int) ?? 0) }
            genres = sorted.prefix(3).compactMap { ($0["name"] as? String)?.capitalized }
        }

        guard artistType != nil || originArea != nil || activeYears != nil || !genres.isEmpty else {
            return nil
        }

        return LastWaveOnlineService.ArtistAboutInfo(
            bio: nil,
            sourceName: nil,
            sourceURL: nil,
            imageURL: nil,
            subscriberCount: nil,
            origin: originArea,
            genres: genres,
            activeYears: activeYears,
            artistType: artistType
        )
    }

    private func resolveViaWikidata(
        name: String,
        topSongs: [Track],
        albums: [LastWaveOnlineService.OnlineAlbum]
    ) async -> LastWaveOnlineService.ArtistAboutInfo? {
        var comps = URLComponents(string: "https://www.wikidata.org/w/api.php")!
        comps.queryItems = [
            URLQueryItem(name: "action", value: "wbsearchentities"),
            URLQueryItem(name: "search", value: name),
            URLQueryItem(name: "language", value: "en"),
            URLQueryItem(name: "uselang", value: "en"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "limit", value: "5")
        ]
        guard let url = comps.url,
              let json = await getJSON(url: url),
              let results = json["search"] as? [[String: Any]] else {
            return nil
        }

        let normName = LastWaveOnlineService.normalizeArtistName(name)
        for item in results {
            guard let entityId = item["id"] as? String else { continue }
            let label = (item["label"] as? String) ?? ""
            let desc = ((item["description"] as? String) ?? "").lowercased()
            let labelNorm = LastWaveOnlineService.normalizeArtistName(label)
            guard labelNorm == normName else { continue }
            guard isMusicianDescription(desc) else { continue }

            // Fetch entity sitelinks (enwiki / newiki)
            var entityComps = URLComponents(string: "https://www.wikidata.org/w/api.php")!
            entityComps.queryItems = [
                URLQueryItem(name: "action", value: "wbgetentities"),
                URLQueryItem(name: "ids", value: entityId),
                URLQueryItem(name: "props", value: "sitelinks|labels"),
                URLQueryItem(name: "format", value: "json")
            ]
            guard let entityURL = entityComps.url,
                  let entityJSON = await getJSON(url: entityURL),
                  let entities = entityJSON["entities"] as? [String: Any],
                  let entity = entities[entityId] as? [String: Any],
                  let sitelinks = entity["sitelinks"] as? [String: Any] else {
                continue
            }

            if let enTitle = (sitelinks["enwiki"] as? [String: Any])?["title"] as? String,
               let summary = await fetchWikipediaSummary(title: enTitle, host: "en.wikipedia.org"),
               verifyWikipediaSummary(summary, expectedName: name, topSongs: topSongs, albums: albums) {
                return summary.toAboutInfo()
            }

            if let neTitle = (sitelinks["newiki"] as? [String: Any])?["title"] as? String,
               let summary = await fetchWikipediaSummary(title: neTitle, host: "ne.wikipedia.org"),
               verifyWikipediaSummary(summary, expectedName: name, topSongs: topSongs, albums: albums, allowDifferentScript: true) {
                return summary.toAboutInfo()
            }
        }
        return nil
    }

    private func searchAndVerifyWikipedia(
        query: String,
        expectedName: String,
        host: String,
        topSongs: [Track],
        albums: [LastWaveOnlineService.OnlineAlbum]
    ) async -> LastWaveOnlineService.ArtistAboutInfo? {
        var comps = URLComponents(string: "https://\(host)/w/api.php")!
        comps.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "list", value: "search"),
            URLQueryItem(name: "srsearch", value: query),
            URLQueryItem(name: "srlimit", value: "5"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = comps.url,
              let json = await getJSON(url: url),
              let queryObj = json["query"] as? [String: Any],
              let hits = queryObj["search"] as? [[String: Any]] else {
            return nil
        }

        for hit in hits {
            guard let title = hit["title"] as? String else { continue }
            guard let summary = await fetchWikipediaSummary(title: title, host: host) else { continue }
            if verifyWikipediaSummary(summary, expectedName: expectedName, topSongs: topSongs, albums: albums) {
                return summary.toAboutInfo()
            }
        }
        return nil
    }

    private struct WikiSummary {
        let title: String
        let type: String
        let description: String
        let extract: String
        let pageURL: URL?
        let imageURL: URL?

        func toAboutInfo() -> LastWaveOnlineService.ArtistAboutInfo {
            LastWaveOnlineService.ArtistAboutInfo(
                bio: extract,
                sourceName: "Wikipedia",
                sourceURL: pageURL,
                imageURL: imageURL,
                subscriberCount: nil,
                origin: nil,
                genres: [],
                activeYears: nil,
                artistType: nil
            )
        }
    }

    private func fetchWikipediaSummary(title: String, host: String) async -> WikiSummary? {
        let underscored = title.replacingOccurrences(of: " ", with: "_")
        guard let encoded = underscored.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://\(host)/api/rest_v1/page/summary/\(encoded)"),
              let json = await getJSON(url: url) else {
            return nil
        }

        let type = (json["type"] as? String) ?? ""
        let extract = ((json["extract"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !extract.isEmpty, type != "disambiguation" else { return nil }

        let desc = (json["description"] as? String) ?? ""
        let pageStr = ((json["content_urls"] as? [String: Any])?["desktop"] as? [String: Any])?["page"] as? String
        let thumbStr = (json["thumbnail"] as? [String: Any])?["source"] as? String

        return WikiSummary(
            title: (json["title"] as? String) ?? title,
            type: type,
            description: desc,
            extract: extract,
            pageURL: pageStr.flatMap(URL.init(string:)),
            imageURL: thumbStr.flatMap(URL.init(string:))
        )
    }

    private func verifyWikipediaSummary(
        _ summary: WikiSummary,
        expectedName: String,
        topSongs: [Track],
        albums: [LastWaveOnlineService.OnlineAlbum],
        allowDifferentScript: Bool = false
    ) -> Bool {
        let normExpected = LastWaveOnlineService.normalizeArtistName(expectedName)
        let strippedTitle = summary.title.replacingOccurrences(
            of: #"\s*\([^)]*\)$"#,
            with: "",
            options: .regularExpression
        )
        let normTitle = LastWaveOnlineService.normalizeArtistName(strippedTitle)

        if !allowDifferentScript && normTitle != normExpected {
            return false
        }

        let combinedLower = (summary.description + " " + summary.extract).lowercased()
        let isMusician = isMusicianDescription(combinedLower)
        guard isMusician else { return false }

        // Extra verification: if we have catalog songs/albums, check if description explicitly confirms music role OR mentions a known song/album
        let hasCatalogMatch = topSongs.contains { song in
            let t = song.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.count >= 3 && summary.extract.localizedCaseInsensitiveContains(t)
        } || albums.contains { album in
            let a = album.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return a.count >= 3 && summary.extract.localizedCaseInsensitiveContains(a)
        }

        let descLower = summary.description.lowercased()
        let strongMusicDesc = descLower.contains("band") || descLower.contains("singer")
            || descLower.contains("musician") || descLower.contains("rapper")
            || descLower.contains("composer") || descLower.contains("songwriter")
            || descLower.contains("गायक") || descLower.contains("ब्यान्ड")

        return strongMusicDesc || hasCatalogMatch
    }

    private func isMusicianDescription(_ text: String) -> Bool {
        let keywords = [
            "singer", "musician", "band", "rock band", "pop band", "rapper",
            "songwriter", "composer", "record producer", "dj", "vocalist",
            "recording artist", "musical artist", "musical group", "duo",
            "गायक", "गायिका", "ब्यान्ड", "सङ्गीत", "संगीत", "गीतकार"
        ]
        return keywords.contains { text.contains($0) }
    }

    // MARK: - Helpers & Disk Cache

    private func merge(
        existing: LastWaveOnlineService.ArtistAboutInfo?,
        external: LastWaveOnlineService.ArtistAboutInfo?
    ) -> LastWaveOnlineService.ArtistAboutInfo? {
        guard existing != nil || external != nil else { return nil }
        return LastWaveOnlineService.ArtistAboutInfo(
            bio: existing?.bio ?? external?.bio,
            sourceName: existing?.bio != nil ? existing?.sourceName : external?.sourceName,
            sourceURL: existing?.bio != nil ? existing?.sourceURL : external?.sourceURL,
            imageURL: existing?.imageURL ?? external?.imageURL,
            subscriberCount: existing?.subscriberCount ?? external?.subscriberCount,
            origin: external?.origin ?? existing?.origin,
            genres: (existing?.genres.isEmpty == false ? existing?.genres : external?.genres) ?? [],
            activeYears: external?.activeYears ?? existing?.activeYears,
            artistType: external?.artistType ?? existing?.artistType
        )
    }

    private func cacheKey(for artist: LastWaveOnlineService.OnlineArtist) -> String {
        if artist.id.hasPrefix("UC") || artist.id.hasPrefix("MPLA") {
            return artist.id
        }
        return "name::" + LastWaveOnlineService.normalizeArtistName(artist.name)
    }

    private func getJSON(url: URL) async -> [String: Any]? {
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            return try JSONSerialization.jsonObject(with: data) as? [String: Any]
        } catch {
            return nil
        }
    }

    private func loadDiskCacheIfNeeded() {
        guard !hasLoadedDiskCache else { return }
        hasLoadedDiskCache = true
        guard let data = try? Data(contentsOf: cacheURL),
              let decoded = try? JSONDecoder().decode([String: CachedEntry].self, from: data) else {
            return
        }
        memoryCache = decoded
    }

    private func saveDiskCache() {
        let trimmed = memoryCache.filter { Date().timeIntervalSince($0.value.fetchedAt) < Self.cacheTTL }
        if let data = try? JSONEncoder().encode(trimmed) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }
}
