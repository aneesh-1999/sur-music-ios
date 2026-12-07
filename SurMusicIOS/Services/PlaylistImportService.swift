import Foundation

struct ImportedTrackEntry: Identifiable, Hashable, Sendable {
    let id = UUID()
    let title: String
    let artist: String
    let album: String?
}

struct ImportedPlaylistDraft: Sendable {
    let suggestedName: String
    let sourceName: String
    let entries: [ImportedTrackEntry]
}

enum PlaylistImportError: LocalizedError {
    case invalidURL
    case unsupportedSource
    case networkFailed(String)
    case noTracksFound

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Please enter a valid Spotify or Apple Music playlist URL."
        case .unsupportedSource:
            return "Unsupported URL. Paste a public Spotify or Apple Music playlist link, or import a CSV file."
        case .networkFailed(let reason):
            return "Could not fetch playlist: \(reason)"
        case .noTracksFound:
            return "No tracks could be extracted from this playlist. Make sure the playlist is public."
        }
    }
}

/// Parses public Spotify playlists, Apple Music playlists, and CSV/text track lists into Sur Music playlists.
actor PlaylistImportService {
    static let shared = PlaylistImportService()

    private let desktopUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    // MARK: - URL Parsing

    func parsePlaylistURL(_ rawURL: String) async throws -> ImportedPlaylistDraft {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)

        // Handle spotify:playlist:<id> URI
        if trimmed.lowercased().hasPrefix("spotify:playlist:") {
            let id = String(trimmed.dropFirst("spotify:playlist:".count))
            return try await fetchSpotifyPlaylist(id: id)
        }

        guard let url = URL(string: trimmed), let host = url.host?.lowercased() else {
            throw PlaylistImportError.invalidURL
        }

        if host.contains("spotify.com") {
            guard let id = extractSpotifyPlaylistID(from: url) else {
                throw PlaylistImportError.invalidURL
            }
            return try await fetchSpotifyPlaylist(id: id)
        }

        if host.contains("music.apple.com") {
            return try await fetchAppleMusicPlaylist(url: url)
        }

        throw PlaylistImportError.unsupportedSource
    }

    private func extractSpotifyPlaylistID(from url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        if let idx = parts.firstIndex(of: "playlist"), idx + 1 < parts.count {
            return parts[idx + 1]
        }
        return nil
    }

    // MARK: - Spotify Public Embed / Page Scraper

    private func fetchSpotifyPlaylist(id: String) async throws -> ImportedPlaylistDraft {
        guard let embedURL = URL(string: "https://open.spotify.com/embed/playlist/\(id)") else {
            throw PlaylistImportError.invalidURL
        }

        var req = URLRequest(url: embedURL)
        req.timeoutInterval = 12
        req.setValue(desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw PlaylistImportError.networkFailed(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw PlaylistImportError.networkFailed("HTTP \(http.statusCode)")
        }

        guard let html = String(data: data, encoding: .utf8) else {
            throw PlaylistImportError.noTracksFound
        }

        if let nextDataJSON = extractScriptJSON(from: html, scriptID: "__NEXT_DATA__"),
           let root = try? JSONSerialization.jsonObject(with: Data(nextDataJSON.utf8)) as? [String: Any],
           let props = root["props"] as? [String: Any],
           let pageProps = props["pageProps"] as? [String: Any],
           let state = pageProps["state"] as? [String: Any],
           let stateData = state["data"] as? [String: Any],
           let entity = stateData["entity"] as? [String: Any] {

            let title = (entity["name"] as? String) ?? (entity["title"] as? String) ?? "Spotify Playlist"
            let trackList = entity["trackList"] as? [[String: Any]] ?? []
            let entries: [ImportedTrackEntry] = trackList.compactMap { item in
                guard let trackTitle = item["title"] as? String, !trackTitle.isEmpty else { return nil }
                let artist = (item["subtitle"] as? String) ?? ""
                return ImportedTrackEntry(
                    title: decodeHTMLEntities(trackTitle),
                    artist: decodeHTMLEntities(artist.replacingOccurrences(of: "\u{00A0}", with: " ")),
                    album: nil
                )
            }

            if !entries.isEmpty {
                return ImportedPlaylistDraft(
                    suggestedName: decodeHTMLEntities(title),
                    sourceName: "Spotify",
                    entries: entries
                )
            }
        }

        throw PlaylistImportError.noTracksFound
    }

    // MARK: - Apple Music Public Page Scraper

    private func fetchAppleMusicPlaylist(url: URL) async throws -> ImportedPlaylistDraft {
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw PlaylistImportError.networkFailed(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw PlaylistImportError.networkFailed("HTTP \(http.statusCode)")
        }

        guard let html = String(data: data, encoding: .utf8) else {
            throw PlaylistImportError.noTracksFound
        }

        // 1. Try JSON-LD <script type="application/ld+json">
        for jsonBlock in extractAllJSONLD(from: html) {
            if let obj = try? JSONSerialization.jsonObject(with: Data(jsonBlock.utf8)) as? [String: Any],
               (obj["@type"] as? String) == "MusicPlaylist" {
                let name = (obj["name"] as? String) ?? "Apple Music Playlist"
                let rawTracks = obj["track"] as? [[String: Any]] ?? []
                let entries: [ImportedTrackEntry] = rawTracks.compactMap { item in
                    guard let title = item["name"] as? String, !title.isEmpty else { return nil }
                    var artist = ""
                    if let byArtist = item["byArtist"] as? [[String: Any]], let first = byArtist.first {
                        artist = (first["name"] as? String) ?? ""
                    } else if let byArtist = item["byArtist"] as? [String: Any] {
                        artist = (byArtist["name"] as? String) ?? ""
                    }
                    let album = (item["inAlbum"] as? [String: Any])?["name"] as? String
                    return ImportedTrackEntry(
                        title: decodeHTMLEntities(title),
                        artist: decodeHTMLEntities(artist),
                        album: album.map { decodeHTMLEntities($0) }
                    )
                }
                if !entries.isEmpty {
                    return ImportedPlaylistDraft(
                        suggestedName: decodeHTMLEntities(name),
                        sourceName: "Apple Music",
                        entries: entries
                    )
                }
            }
        }

        // 2. Fallback: Apple Music SSR serialized-server-data JSON
        if let ssrJSON = extractScriptJSON(from: html, scriptID: "serialized-server-data"),
           let ssrRoot = try? JSONSerialization.jsonObject(with: Data(ssrJSON.utf8)) {
            let playlistName = extractTitleFromHTML(html) ?? "Apple Music Playlist"
            var found: [ImportedTrackEntry] = []
            collectAppleMusicTracks(in: ssrRoot, into: &found)
            if !found.isEmpty {
                return ImportedPlaylistDraft(
                    suggestedName: playlistName,
                    sourceName: "Apple Music",
                    entries: deduplicateEntries(found)
                )
            }
        }

        throw PlaylistImportError.noTracksFound
    }

    private func collectAppleMusicTracks(in node: Any, into results: inout [ImportedTrackEntry]) {
        if let dict = node as? [String: Any] {
            if let title = dict["title"] as? String,
               let subtitleLinks = dict["subtitleLinks"] as? [[String: Any]],
               let firstArtist = subtitleLinks.first?["title"] as? String,
               !title.isEmpty, !firstArtist.isEmpty {
                results.append(ImportedTrackEntry(title: title, artist: firstArtist, album: nil))
            }
            for value in dict.values {
                collectAppleMusicTracks(in: value, into: &results)
            }
        } else if let array = node as? [Any] {
            for item in array {
                collectAppleMusicTracks(in: item, into: &results)
            }
        }
    }

    private func deduplicateEntries(_ entries: [ImportedTrackEntry]) -> [ImportedTrackEntry] {
        var seen = Set<String>()
        return entries.filter { entry in
            let key = "\(entry.title.lowercased())::\(entry.artist.lowercased())"
            return seen.insert(key).inserted
        }
    }

    // MARK: - CSV / Plain Text Parser

    nonisolated func parseCSVOrText(content: String, defaultName: String = "Imported Playlist") throws -> ImportedPlaylistDraft {
        let lines = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }

        guard !lines.isEmpty else { throw PlaylistImportError.noTracksFound }

        let firstCols = parseCSVRow(lines[0]).map { $0.lowercased().trimmingCharacters(in: .whitespaces) }
        let looksLikeCSVHeader = firstCols.count >= 2 && firstCols.contains(where: {
            $0.contains("track") || $0.contains("title") || $0.contains("song") || $0 == "name"
        })

        var entries: [ImportedTrackEntry] = []

        if looksLikeCSVHeader {
            let titleIdx = firstCols.firstIndex(where: {
                $0 == "track name" || $0 == "track" || $0 == "title" || $0 == "song" || $0 == "name" || $0.contains("track name")
            }) ?? 0
            let artistIdx = firstCols.firstIndex(where: {
                $0.contains("artist")
            }) ?? 1
            let albumIdx = firstCols.firstIndex(where: {
                $0.contains("album")
            })

            for row in lines.dropFirst() {
                let cols = parseCSVRow(row)
                guard titleIdx < cols.count else { continue }
                let title = cols[titleIdx].trimmingCharacters(in: .whitespacesAndNewlines)
                let artist = artistIdx < cols.count ? cols[artistIdx].trimmingCharacters(in: .whitespacesAndNewlines) : ""
                let album = albumIdx.flatMap { $0 < cols.count ? cols[$0].trimmingCharacters(in: .whitespacesAndNewlines) : nil }
                if !title.isEmpty {
                    entries.append(ImportedTrackEntry(title: title, artist: artist, album: album))
                }
            }
        } else {
            // Try plain CSV ("Title,Artist") or "Title - Artist" lines
            for line in lines {
                let cols = parseCSVRow(line)
                if cols.count >= 2 && line.contains(",") {
                    let title = cols[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    let artist = cols[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !title.isEmpty {
                        entries.append(ImportedTrackEntry(title: title, artist: artist, album: nil))
                        continue
                    }
                }
                if let sepRange = line.range(of: " - ") {
                    let title = String(line[..<sepRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let artist = String(line[sepRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if !title.isEmpty {
                        entries.append(ImportedTrackEntry(title: title, artist: artist, album: nil))
                    }
                } else {
                    entries.append(ImportedTrackEntry(title: line, artist: "", album: nil))
                }
            }
        }

        guard !entries.isEmpty else { throw PlaylistImportError.noTracksFound }

        return ImportedPlaylistDraft(
            suggestedName: defaultName,
            sourceName: "CSV / Text",
            entries: entries
        )
    }

    private nonisolated func parseCSVRow(_ line: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        var idx = line.startIndex

        while idx < line.endIndex {
            let ch = line[idx]
            if ch == "\"" {
                let next = line.index(after: idx)
                if inQuotes && next < line.endIndex && line[next] == "\"" {
                    current.append("\"")
                    idx = line.index(after: next)
                    continue
                }
                inQuotes.toggle()
            } else if ch == "," && !inQuotes {
                fields.append(current)
                current = ""
            } else {
                current.append(ch)
            }
            idx = line.index(after: idx)
        }
        fields.append(current)
        return fields
    }

    // MARK: - Track Resolution

    func resolveEntry(_ entry: ImportedTrackEntry) async -> Track? {
        let query = entry.artist.isEmpty ? entry.title : "\(entry.title) \(entry.artist)"
        guard let candidates = try? await LastWaveOnlineService.shared.searchSongs(query: query, limit: 5),
              !candidates.isEmpty else {
            return nil
        }

        let targetTitle = entry.title.lowercased()
        let targetArtist = entry.artist.lowercased()

        if let exact = candidates.first(where: { candidate in
            let cTitle = candidate.title.lowercased()
            let cArtist = candidate.artist.lowercased()
            let titleMatches = cTitle.contains(targetTitle) || targetTitle.contains(cTitle)
            let artistMatches = targetArtist.isEmpty || cArtist.contains(targetArtist) || targetArtist.contains(cArtist)
            return titleMatches && artistMatches
        }) {
            return exact
        }

        return candidates.first
    }

    // MARK: - HTML Helpers

    private func extractScriptJSON(from html: String, scriptID: String) -> String? {
        let pattern = "<script[^>]*id=[\"']\(NSRegularExpression.escapedPattern(for: scriptID))[\"'][^>]*>(.*?)</script>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        return String(html[range])
    }

    private func extractAllJSONLD(from html: String) -> [String] {
        let pattern = "<script[^>]*type=[\"']application/ld\\+json[\"'][^>]*>(.*?)</script>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else {
            return []
        }
        return regex.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { match in
            guard match.numberOfRanges >= 2, let range = Range(match.range(at: 1), in: html) else { return nil }
            return String(html[range])
        }
    }

    private func extractTitleFromHTML(_ html: String) -> String? {
        let pattern = "<meta[^>]*property=[\"']og:title[\"'][^>]*content=[\"'](.*?)[\"']"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        let raw = decodeHTMLEntities(String(html[range]))
        return raw.replacingOccurrences(of: " on Apple Music", with: "")
    }

    private func decodeHTMLEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}
