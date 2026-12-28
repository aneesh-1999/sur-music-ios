import Foundation
import AVFoundation
import UIKit
import Observation
import UniformTypeIdentifiers

/// Manages the local music library, metadata extraction, playlists, and persistence.
@MainActor
@Observable
final class MusicLibraryStore {
    static let supportedExtensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "aiff", "aif", "flac", "alac", "caf", "mp2"
    ]

    private(set) var tracks: [Track] = []
    private(set) var playlists: [Playlist] = []
    private(set) var recentlyPlayed: [Track] = []
    private(set) var recentSearches: [String] = []
    private(set) var followedArtists: [LastWaveOnlineService.OnlineArtist] = []
    private(set) var isScanning: Bool = false
    private(set) var scanProgressMessage: String = ""
    private(set) var activeDownloads: Set<String> = []
    private(set) var downloadErrorMessage: String?

    // In-memory + disk-persisted session caches so tab switches & cold launches show Home instantly
    var cachedHomeSections: LastWaveOnlineService.HomeSections?
    var cachedPersonalizedFeed: LastWaveOnlineService.PersonalizedHomeFeed?
    var cachedPersonalizedSignature: String = ""
    var cachedPersonalizedTracks: [Track] = []
    var cachedPersonalizedSeedTitle: String = ""
    var cachedHomeUpdatedAt: Date?
    var lastSearchQuery: String = ""
    var lastSearchArtists: [LastWaveOnlineService.OnlineArtist] = []
    var lastSearchSongs: [Track] = []

    private let storageURL: URL
    private let homeCacheURL: URL
    private let downloadsDirectory: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("SurMusic", isDirectory: true)
        let dlDir = dir.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: dlDir, withIntermediateDirectories: true)
        self.storageURL = dir.appendingPathComponent("library.json")
        self.homeCacheURL = dir.appendingPathComponent("home_cache.json")
        self.downloadsDirectory = dlDir
        load()
        loadHomeCache()
    }

    // MARK: - Derived Collections

    var albums: [Album] {
        let grouped = Dictionary(grouping: tracks) { track in
            "\(track.album.lowercased())::\(track.albumArtist.lowercased())"
        }
        return grouped.map { key, groupTracks in
            let sorted = groupTracks.sorted {
                ($0.discNumber ?? 1, $0.trackNumber ?? 999, $0.title)
                < ($1.discNumber ?? 1, $1.trackNumber ?? 999, $1.title)
            }
            let first = sorted[0]
            let artwork = sorted.compactMap(\.artworkData).first
            let artworkURL = sorted.compactMap(\.artworkURL).first
            return Album(
                id: key,
                title: first.album,
                artist: first.albumArtist,
                year: sorted.compactMap(\.year).first,
                artworkData: artwork,
                artworkURL: artworkURL,
                tracks: sorted
            )
        }
        .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    var artists: [Artist] {
        let grouped = Dictionary(grouping: tracks) { $0.artist.lowercased() }
        return grouped.map { key, artistTracks in
            let displayName = artistTracks.first?.artist ?? "Unknown Artist"
            let artistAlbums = albums.filter {
                $0.artist.caseInsensitiveCompare(displayName) == .orderedSame
            }
            let sortedTracks = artistTracks.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
            return Artist(
                id: key,
                name: displayName,
                albums: artistAlbums,
                tracks: sortedTracks
            )
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var favoriteTracks: [Track] {
        tracks.filter(\.isFavorite)
    }

    var downloadedTracks: [Track] {
        tracks.filter { $0.isOnline && $0.isDownloaded }
    }

    /// Restored tracks that were previously downloaded and are ready for 1-tap re-download.
    var pendingRedownloadTracks: [Track] {
        tracks.filter { $0.isOnline && $0.wasDownloaded && !$0.isDownloaded }
    }

    var recentlyAddedTracks: [Track] {
        tracks.sorted { $0.dateAdded > $1.dateAdded }
    }

    var recentlyAddedAlbums: [Album] {
        let sortedAlbums = albums.sorted { lhs, rhs in
            let lhsDate = lhs.tracks.map(\.dateAdded).max() ?? .distantPast
            let rhsDate = rhs.tracks.map(\.dateAdded).max() ?? .distantPast
            return lhsDate > rhsDate
        }
        return sortedAlbums
    }

    func tracks(in playlist: Playlist) -> [Track] {
        let byID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        return playlist.trackIDs.compactMap { byID[$0] }
    }

    func filteredTracks(query: String) -> [Track] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return tracks }
        return tracks.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
            || $0.artist.localizedCaseInsensitiveContains(trimmed)
            || $0.album.localizedCaseInsensitiveContains(trimmed)
            || $0.genre.localizedCaseInsensitiveContains(trimmed)
        }
    }

    // MARK: - Importing (iOS Files / Document Picker URLs)

    func importSecurityScopedURLs(_ urls: [URL]) {
        Task {
            var accessed: [URL] = []
            for url in urls {
                if url.startAccessingSecurityScopedResource() {
                    accessed.append(url)
                }
            }
            defer {
                for url in accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            await importURLs(urls)
        }
    }

    func importURLs(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        isScanning = true
        scanProgressMessage = "Scanning audio files..."

        var audioURLs: [URL] = []
        var playlistURLs: [URL] = []

        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
                if isDir.boolValue {
                    audioURLs.append(contentsOf: collectAudioFiles(in: url))
                } else {
                    let ext = url.pathExtension.lowercased()
                    if Self.supportedExtensions.contains(ext) {
                        audioURLs.append(url)
                    } else if ext == "m3u" || ext == "m3u8" {
                        playlistURLs.append(url)
                    }
                }
            }
        }

        let existingPaths = Set(tracks.map { $0.url.standardizedFileURL.path })
        let newURLs = audioURLs.filter { !existingPaths.contains($0.standardizedFileURL.path) }

        if !newURLs.isEmpty {
            scanProgressMessage = "Reading metadata for \(newURLs.count) tracks..."
            let extracted = await Self.extractMetadataBatch(for: newURLs)
            tracks.append(contentsOf: extracted)
        }

        for m3uURL in playlistURLs {
            await importM3UPlaylist(from: m3uURL)
        }

        save()
        isScanning = false
        scanProgressMessage = ""
    }

    private func collectAudioFiles(in directory: URL) -> [URL] {
        var found: [URL] = []
        let keys: [URLResourceKey] = [.isRegularFileKey, .isHiddenKey]
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return found
        }

        for case let fileURL as URL in enumerator {
            if Self.supportedExtensions.contains(fileURL.pathExtension.lowercased()) {
                found.append(fileURL)
            }
        }
        return found
    }

    private func importM3UPlaylist(from url: URL) async {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return }
        let baseDir = url.deletingLastPathComponent()
        let lines = content.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }

        var resolvedURLs: [URL] = []
        for line in lines {
            let candidate = line.hasPrefix("/")
                ? URL(fileURLWithPath: line)
                : baseDir.appendingPathComponent(line)
            if FileManager.default.fileExists(atPath: candidate.path),
               Self.supportedExtensions.contains(candidate.pathExtension.lowercased()) {
                resolvedURLs.append(candidate.standardizedFileURL)
            }
        }

        let existingByPath = Dictionary(
            tracks.map { ($0.url.standardizedFileURL.path, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let missing = resolvedURLs.filter { existingByPath[$0.path] == nil }
        if !missing.isEmpty {
            let extracted = await Self.extractMetadataBatch(for: missing)
            tracks.append(contentsOf: extracted)
        }

        let updatedByPath = Dictionary(
            tracks.map { ($0.url.standardizedFileURL.path, $0.id) },
            uniquingKeysWith: { first, _ in first }
        )
        let ids = resolvedURLs.compactMap { updatedByPath[$0.path] }
        if !ids.isEmpty {
            let name = url.deletingPathExtension().lastPathComponent
            playlists.append(Playlist(name: name, trackIDs: ids))
        }
    }

    // MARK: - Track & Playlist Mutations

    func downloadTrack(_ track: Track) async {
        guard let videoId = track.videoId else { return }
        guard !activeDownloads.contains(videoId) else { return }

        let saved = addOnlineTrack(track)
        if saved.isDownloaded { return }

        activeDownloads.insert(videoId)
        downloadErrorMessage = nil
        defer { activeDownloads.remove(videoId) }

        do {
            let resolved = try await LastWaveOnlineService.shared.resolveStream(
                videoId: videoId,
                title: track.title,
                artist: track.artist,
                album: track.album,
                duration: track.duration
            )
            var req = URLRequest(url: resolved.url)
            req.timeoutInterval = 120
            for (k, v) in resolved.headers {
                req.setValue(v, forHTTPHeaderField: k)
            }

            let destination = downloadsDirectory.appendingPathComponent("\(videoId).m4a")
            if FileManager.default.fileExists(atPath: destination.path) {
                try? FileManager.default.removeItem(at: destination)
            }

            if resolved.url.pathExtension.lowercased() == "m3u8" || resolved.url.absoluteString.contains(".m3u8") {
                try await exportHLSStream(url: resolved.url, headers: resolved.headers, to: destination)
            } else if resolved.url.host?.contains("googlevideo.com") == true {
                try await downloadChunkedRangeStream(url: resolved.url, headers: resolved.headers, to: destination)
            } else {
                let (tempURL, response) = try await URLSession.shared.download(for: req)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                try FileManager.default.moveItem(at: tempURL, to: destination)
            }

            var fetchedArtworkData: Data? = saved.artworkData
            if fetchedArtworkData == nil, let artURL = saved.artworkURL {
                fetchedArtworkData = try? await URLSession.shared.data(from: artURL).0
            }

            await embedMP4MetadataWithTimeout(at: destination, track: saved, artworkData: fetchedArtworkData)

            if let idx = tracks.firstIndex(where: { $0.id == saved.id }) {
                tracks[idx].localFileURL = destination
                tracks[idx].wasDownloaded = true
                if let fetchedArtworkData {
                    tracks[idx].artworkData = fetchedArtworkData
                }
                save()
            }

            Task { [weak self] in
                await self?.saveSidecarLRC(for: saved, videoId: videoId)
            }
        } catch {
            downloadErrorMessage = "Failed to download \"\(track.title)\": \(error.localizedDescription)"
        }
    }

    private func downloadChunkedRangeStream(
        url: URL,
        headers: [String: String],
        to destination: URL
    ) async throws {
        let chunkSize = 512 * 1024
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 120
        let session = URLSession(configuration: cfg)

        var firstReq = URLRequest(url: url)
        firstReq.timeoutInterval = 15
        for (k, v) in headers { firstReq.setValue(v, forHTTPHeaderField: k) }
        firstReq.setValue("bytes=0-\(chunkSize - 1)", forHTTPHeaderField: "Range")

        let (firstData, firstResp) = try await session.data(for: firstReq)
        guard let http = firstResp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }
        try handle.write(contentsOf: firstData)

        var totalBytes: Int64?
        if let cr = http.value(forHTTPHeaderField: "Content-Range"),
           let slashIdx = cr.lastIndex(of: "/"),
           let parsedTotal = Int64(cr[cr.index(after: slashIdx)...]) {
            totalBytes = parsedTotal
        }

        if http.statusCode == 200 || totalBytes == nil {
            return
        }

        var offset = Int64(firstData.count)
        let targetTotal = totalBytes ?? offset
        while offset < targetTotal {
            try Task.checkCancellation()
            let end = min(offset + Int64(chunkSize) - 1, targetTotal - 1)
            var req = URLRequest(url: url)
            req.timeoutInterval = 15
            for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
            req.setValue("bytes=\(offset)-\(end)", forHTTPHeaderField: "Range")

            let (chunkData, chunkResp) = try await session.data(for: req)
            guard let chunkHTTP = chunkResp as? HTTPURLResponse,
                  (200...299).contains(chunkHTTP.statusCode),
                  !chunkData.isEmpty else {
                throw URLError(.cannotLoadFromNetwork)
            }
            try handle.write(contentsOf: chunkData)
            offset += Int64(chunkData.count)
        }
    }

    private func exportHLSStream(url: URL, headers: [String: String], to destination: URL) async throws {
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw URLError(.cannotCreateFile)
        }
        export.outputURL = destination
        export.outputFileType = .m4a
        await export.export()
        if export.status != .completed {
            throw export.error ?? URLError(.cannotCreateFile)
        }
    }

    private func embedMP4MetadataWithTimeout(at fileURL: URL, track: Track, artworkData: Data?) async {
        guard let fh = try? FileHandle(forReadingFrom: fileURL),
              let header = try? fh.read(upToCount: 12) else {
            return
        }
        try? fh.close()
        let isMP4 = header.count >= 8 && String(data: header[4..<8], encoding: .ascii) == "ftyp"
        guard isMP4 else { return }

        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                await self.embedMP4Metadata(at: fileURL, track: track, artworkData: artworkData)
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
            }
            _ = await group.next()
            group.cancelAll()
        }
    }

    private func embedMP4Metadata(at fileURL: URL, track: Track, artworkData: Data?) async {
        let asset = AVURLAsset(url: fileURL)
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            return
        }
        let taggedTemp = fileURL.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).m4a")
        var items: [AVMetadataItem] = []

        func makeItem(_ identifier: AVMetadataIdentifier, value: Any) -> AVMetadataItem {
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value as? (NSCopying & NSObjectProtocol)
            return item
        }

        items.append(makeItem(.commonIdentifierTitle, value: track.title))
        items.append(makeItem(.commonIdentifierArtist, value: track.artist))
        if !track.album.isEmpty {
            items.append(makeItem(.commonIdentifierAlbumName, value: track.album))
        }
        if let artworkData {
            items.append(makeItem(.commonIdentifierArtwork, value: artworkData as NSData))
        }

        export.metadata = items
        export.outputURL = taggedTemp
        export.outputFileType = .m4a
        await export.export()

        if export.status == .completed, FileManager.default.fileExists(atPath: taggedTemp.path) {
            try? FileManager.default.removeItem(at: fileURL)
            try? FileManager.default.moveItem(at: taggedTemp, to: fileURL)
        } else {
            try? FileManager.default.removeItem(at: taggedTemp)
        }
    }

    private func saveSidecarLRC(for track: Track, videoId: String) async {
        guard let lyrics = await LyricsService.shared.fetchLyrics(
            title: track.title,
            artist: track.artist,
            duration: track.duration
        ), !lyrics.lines.isEmpty else {
            return
        }

        var lrcLines: [String] = [
            "[ti:\(track.title)]",
            "[ar:\(track.artist)]"
        ]
        if !track.album.isEmpty {
            lrcLines.append("[al:\(track.album)]")
        }
        for line in lyrics.lines {
            if let t = line.time {
                let mins = Int(t) / 60
                let secs = t - Double(mins * 60)
                lrcLines.append(String(format: "[%02d:%05.2f]%@", mins, secs, line.text))
            } else {
                lrcLines.append(line.text)
            }
        }
        let lrcURL = downloadsDirectory.appendingPathComponent("\(videoId).lrc")
        try? lrcLines.joined(separator: "\n").write(to: lrcURL, atomically: true, encoding: .utf8)
    }

    func removeDownload(trackID: UUID) {
        guard let idx = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        if let localURL = tracks[idx].localFileURL {
            try? FileManager.default.removeItem(at: localURL)
            let lrcURL = localURL.deletingPathExtension().appendingPathExtension("lrc")
            try? FileManager.default.removeItem(at: lrcURL)
        }
        tracks[idx].localFileURL = nil
        save()
    }

    func addOnlineTrack(_ track: Track, favorite: Bool = false) -> Track {
        if let videoId = track.videoId,
           let idx = tracks.firstIndex(where: { $0.videoId == videoId }) {
            if favorite {
                tracks[idx].isFavorite = true
                save()
            }
            return tracks[idx]
        }
        var copy = track
        if favorite {
            copy.isFavorite = true
        }
        tracks.insert(copy, at: 0)
        save()
        return copy
    }

    func toggleFavorite(trackID: UUID) {
        guard let idx = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        tracks[idx].isFavorite.toggle()
        save()
    }

    func incrementPlayCount(trackID: UUID) {
        guard let idx = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        tracks[idx].playCount += 1
        save()
    }

    func recordPlayback(of track: Track) {
        recentlyPlayed.removeAll { existing in
            if let vid = track.videoId, let eVid = existing.videoId {
                return vid == eVid
            }
            return existing.id == track.id
        }
        var updated = track
        updated.playCount += 1
        updated.lastPlayedAt = Date()
        recentlyPlayed.insert(updated, at: 0)
        if recentlyPlayed.count > 200 {
            recentlyPlayed = Array(recentlyPlayed.prefix(200))
        }

        if let idx = tracks.firstIndex(where: {
            if let vid = track.videoId, let tVid = $0.videoId { return vid == tVid }
            return $0.id == track.id
        }) {
            tracks[idx].playCount += 1
            tracks[idx].lastPlayedAt = updated.lastPlayedAt
        }
        save()
    }

    func removeFromHistory(track: Track) {
        recentlyPlayed.removeAll { existing in
            if let vid = track.videoId, let eVid = existing.videoId {
                return vid == eVid
            }
            return existing.id == track.id
        }
        save()
    }

    func recordSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentSearches.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        recentSearches.insert(trimmed, at: 0)
        if recentSearches.count > 10 {
            recentSearches = Array(recentSearches.prefix(10))
        }
        save()
    }

    func clearRecentSearches() {
        recentSearches.removeAll()
        save()
    }

    func removeTrack(id: UUID) {
        tracks.removeAll { $0.id == id }
        for i in playlists.indices {
            playlists[i].trackIDs.removeAll { $0 == id }
        }
        save()
    }

    @discardableResult
    func createPlaylist(name: String, initialTrackIDs: [UUID] = []) -> Playlist {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let playlist = Playlist(
            name: trimmed.isEmpty ? "Untitled Playlist" : trimmed,
            trackIDs: initialTrackIDs
        )
        playlists.append(playlist)
        save()
        return playlist
    }

    /// Saves the current playback queue (including online tracks) as a new library playlist.
    @discardableResult
    func saveQueueAsPlaylist(name: String, tracks queueTracks: [Track]) -> Playlist {
        var ids: [UUID] = []
        var seen: Set<UUID> = []
        for track in queueTracks {
            let resolvedID: UUID
            if let existing = tracks.first(where: { $0.id == track.id || ($0.videoId != nil && $0.videoId == track.videoId) }) {
                resolvedID = existing.id
            } else {
                tracks.append(track)
                resolvedID = track.id
            }
            if seen.insert(resolvedID).inserted {
                ids.append(resolvedID)
            }
        }
        return createPlaylist(name: name, initialTrackIDs: ids)
    }

    /// Exports a playlist into standard M3U8 text format.
    func exportPlaylistAsM3U8(_ playlist: Playlist) -> String {
        var lines = ["#EXTM3U", "#PLAYLIST:\(playlist.name)"]
        for tid in playlist.trackIDs {
            guard let track = tracks.first(where: { $0.id == tid }) else { continue }
            let dur = Int(track.duration.rounded())
            lines.append("#EXTINF:\(dur),\(track.artist) - \(track.title)")
            if let local = track.localFileURL {
                lines.append(local.path)
            } else if let vid = track.videoId {
                lines.append("https://music.youtube.com/watch?v=\(vid)")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    func renamePlaylist(id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[idx].name = trimmed
        save()
    }

    func deletePlaylist(id: UUID) {
        playlists.removeAll { $0.id == id }
        save()
    }

    func updatePlaylistDetails(id: UUID, name: String, details: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[idx].name = trimmed
        playlists[idx].details = details.trimmingCharacters(in: .whitespacesAndNewlines)
        save()
    }

    func setPlaylistArtwork(playlistID: UUID, imageData: Data) {
        guard let image = UIImage(data: imageData),
              let jpegData = Self.resizedJPEGData(from: image, maxDimension: 600),
              let idx = playlists.firstIndex(where: { $0.id == playlistID }) else {
            return
        }
        playlists[idx].customArtworkData = jpegData
        save()
    }

    // MARK: - Followed Artists

    func isFollowingArtist(_ artist: LastWaveOnlineService.OnlineArtist) -> Bool {
        let targetName = artist.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return followedArtists.contains {
            $0.id == artist.id || $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == targetName
        }
    }

    func toggleFollowArtist(_ artist: LastWaveOnlineService.OnlineArtist) {
        let targetName = artist.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let idx = followedArtists.firstIndex(where: {
            $0.id == artist.id || $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == targetName
        }) {
            followedArtists.remove(at: idx)
        } else {
            followedArtists.insert(artist, at: 0)
        }
        save()
    }

    func clearPlaylistArtwork(playlistID: UUID) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[idx].customArtworkData = nil
        save()
    }

    private static func resizedJPEGData(from image: UIImage, maxDimension: CGFloat) -> Data? {
        let orig = image.size
        guard orig.width > 0 && orig.height > 0 else { return nil }
        let scale = min(1.0, maxDimension / max(orig.width, orig.height))
        let targetSize = CGSize(width: round(orig.width * scale), height: round(orig.height * scale))
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: 0.82)
    }

    // MARK: - Storage & Maintenance

    func downloadedStorageSummary() -> (count: Int, formattedSize: String) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: downloadsDirectory, includingPropertiesForKeys: [.fileSizeKey]) else {
            return (0, "0 KB")
        }
        var totalBytes: Int64 = 0
        for file in files {
            if let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                totalBytes += Int64(size)
            }
        }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return (downloadedTracks.count, formatter.string(fromByteCount: totalBytes))
    }

    func downloadsFolderURL() -> URL {
        downloadsDirectory
    }

    func clearAllDownloads() {
        let fm = FileManager.default
        if let files = try? fm.contentsOfDirectory(at: downloadsDirectory, includingPropertiesForKeys: nil) {
            for file in files {
                try? fm.removeItem(at: file)
            }
        }
        for i in tracks.indices {
            tracks[i].localFileURL = nil
        }
        save()
    }

    func clearRecentlyPlayed() {
        recentlyPlayed.removeAll()
        cachedPersonalizedFeed = nil
        cachedPersonalizedSignature = ""
        cachedPersonalizedTracks = []
        cachedPersonalizedSeedTitle = ""
        save()
    }

    func addTrack(_ trackID: UUID, toPlaylist playlistID: UUID) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        if !playlists[idx].trackIDs.contains(trackID) {
            playlists[idx].trackIDs.append(trackID)
            save()
        }
    }

    func removeTrack(at offsets: IndexSet, fromPlaylist playlistID: UUID) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[idx].trackIDs.remove(atOffsets: offsets)
        save()
    }

    // MARK: - Metadata Extraction

    private static func extractMetadataBatch(for urls: [URL]) async -> [Track] {
        await withTaskGroup(of: Track?.self) { group in
            for url in urls {
                group.addTask {
                    await extractMetadata(from: url)
                }
            }
            var results: [Track] = []
            for await track in group {
                if let track {
                    results.append(track)
                }
            }
            return results
        }
    }

    private static func extractMetadata(from url: URL) async -> Track {
        let asset = AVURLAsset(url: url)
        let fallbackTitle = url.deletingPathExtension().lastPathComponent

        var title = fallbackTitle
        var artist = "Unknown Artist"
        var album = "Unknown Album"
        var artworkData: Data?
        var durationSeconds: TimeInterval = 0

        if let duration = try? await asset.load(.duration) {
            let secs = CMTimeGetSeconds(duration)
            if secs.isFinite && secs > 0 {
                durationSeconds = secs
            }
        }

        if let commonMetadata = try? await asset.load(.commonMetadata) {
            for item in commonMetadata {
                guard let key = item.commonKey else { continue }
                switch key {
                case .commonKeyTitle:
                    if let val = try? await item.load(.stringValue), !val.isEmpty {
                        title = val
                    }
                case .commonKeyArtist:
                    if let val = try? await item.load(.stringValue), !val.isEmpty {
                        artist = val
                    }
                case .commonKeyAlbumName:
                    if let val = try? await item.load(.stringValue), !val.isEmpty {
                        album = val
                    }
                case .commonKeyArtwork:
                    if let data = try? await item.load(.dataValue) {
                        artworkData = data
                    }
                default:
                    break
                }
            }
        }

        return Track(
            url: url,
            title: title,
            artist: artist,
            album: album,
            duration: durationSeconds,
            artworkData: artworkData
        )
    }

    // MARK: - Backup & Restore (Lightweight, No Audio Files)

    struct BackupPreferences: Codable {
        var lyricsAutoScroll: Bool
        var lyricsFontSizeRaw: String
        var preferredVideoQualityRaw: String
        var animatedCanvasEnabled: Bool
        var crossfadeSeconds: Double
        var lyricsOffsetsMs: [String: Double]
    }

    struct SurMusicBackup: Codable {
        var version: Int
        var exportedAt: Date
        var userDisplayName: String
        var tracks: [Track]
        var playlists: [Playlist]
        var recentlyPlayed: [Track]
        var recentSearches: [String]
        var followedArtists: [LastWaveOnlineService.OnlineArtist]
        var preferences: BackupPreferences?
    }

    struct RestoreSummary {
        let trackCount: Int
        let playlistCount: Int
        let followedArtistCount: Int
        let pendingDownloadCount: Int
        let restoredUserName: String
    }

    func exportBackupData(preferences: AppPreferences) throws -> Data {
        let strippedTracks = tracks.map { track -> Track in
            var copy = track
            copy.wasDownloaded = track.wasDownloaded || (track.isOnline && track.isDownloaded)
            copy.localFileURL = nil
            copy.artworkData = nil
            return copy
        }
        let strippedRecent = recentlyPlayed.map { track -> Track in
            var copy = track
            copy.localFileURL = nil
            copy.artworkData = nil
            return copy
        }
        let strippedPlaylists = playlists.map { pl -> Playlist in
            var copy = pl
            copy.customArtworkData = nil
            return copy
        }

        let prefs = BackupPreferences(
            lyricsAutoScroll: preferences.lyricsAutoScroll,
            lyricsFontSizeRaw: preferences.lyricsFontSize.rawValue,
            preferredVideoQualityRaw: preferences.preferredVideoQuality.rawValue,
            animatedCanvasEnabled: preferences.animatedCanvasEnabled,
            crossfadeSeconds: preferences.crossfadeSeconds,
            lyricsOffsetsMs: preferences.lyricsOffsetsMs
        )

        let backup = SurMusicBackup(
            version: 1,
            exportedAt: Date(),
            userDisplayName: preferences.userDisplayName,
            tracks: strippedTracks,
            playlists: strippedPlaylists,
            recentlyPlayed: strippedRecent,
            recentSearches: recentSearches,
            followedArtists: followedArtists,
            preferences: prefs
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(backup)
    }

    @discardableResult
    func restoreBackupData(_ data: Data, preferences: AppPreferences) throws -> RestoreSummary {
        let backup = try JSONDecoder().decode(SurMusicBackup.self, from: data)

        // Keep only online tracks or local files that actually exist on this Mac
        self.tracks = backup.tracks.filter { $0.isOnline || FileManager.default.fileExists(atPath: $0.url.path) }
        self.playlists = backup.playlists
        self.recentlyPlayed = backup.recentlyPlayed.filter { $0.isOnline || FileManager.default.fileExists(atPath: $0.url.path) }
        self.recentSearches = backup.recentSearches
        self.followedArtists = backup.followedArtists

        if !backup.userDisplayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            preferences.userDisplayName = backup.userDisplayName
        }

        if let prefs = backup.preferences {
            preferences.lyricsAutoScroll = prefs.lyricsAutoScroll
            if let scale = LyricsFontScale(rawValue: prefs.lyricsFontSizeRaw) {
                preferences.lyricsFontSize = scale
            }
            if let qual = VideoQualityPreference(rawValue: prefs.preferredVideoQualityRaw) {
                preferences.preferredVideoQuality = qual
            }
            preferences.animatedCanvasEnabled = prefs.animatedCanvasEnabled
            preferences.crossfadeSeconds = prefs.crossfadeSeconds
            preferences.lyricsOffsetsMs = prefs.lyricsOffsetsMs
        }

        save()

        return RestoreSummary(
            trackCount: self.tracks.count,
            playlistCount: self.playlists.count,
            followedArtistCount: self.followedArtists.count,
            pendingDownloadCount: self.pendingRedownloadTracks.count,
            restoredUserName: preferences.userDisplayName
        )
    }

    // MARK: - Persistence

    private struct LibrarySnapshot: Codable {
        var tracks: [Track]
        var playlists: [Playlist]
        var recentlyPlayed: [Track]
        var recentSearches: [String]
        var followedArtists: [LastWaveOnlineService.OnlineArtist]

        init(
            tracks: [Track],
            playlists: [Playlist],
            recentlyPlayed: [Track],
            recentSearches: [String],
            followedArtists: [LastWaveOnlineService.OnlineArtist]
        ) {
            self.tracks = tracks
            self.playlists = playlists
            self.recentlyPlayed = recentlyPlayed
            self.recentSearches = recentSearches
            self.followedArtists = followedArtists
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.tracks = try c.decodeIfPresent([Track].self, forKey: .tracks) ?? []
            self.playlists = try c.decodeIfPresent([Playlist].self, forKey: .playlists) ?? []
            self.recentlyPlayed = try c.decodeIfPresent([Track].self, forKey: .recentlyPlayed) ?? []
            self.recentSearches = try c.decodeIfPresent([String].self, forKey: .recentSearches) ?? []
            self.followedArtists = try c.decodeIfPresent([LastWaveOnlineService.OnlineArtist].self, forKey: .followedArtists) ?? []
        }
    }

    private func save() {
        let snapshot = LibrarySnapshot(
            tracks: tracks,
            playlists: playlists,
            recentlyPlayed: recentlyPlayed,
            recentSearches: recentSearches,
            followedArtists: followedArtists
        )
        do {
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            // Non-fatal persistence failure
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let snapshot = try? JSONDecoder().decode(LibrarySnapshot.self, from: data) else {
            return
        }
        self.tracks = snapshot.tracks.filter { $0.isOnline || FileManager.default.fileExists(atPath: $0.url.path) }
        self.playlists = snapshot.playlists
        self.recentlyPlayed = snapshot.recentlyPlayed.filter { $0.isOnline || FileManager.default.fileExists(atPath: $0.url.path) }
        self.recentSearches = snapshot.recentSearches
        self.followedArtists = snapshot.followedArtists
    }

    private struct HomeCacheSnapshot: Codable {
        var sections: LastWaveOnlineService.HomeSections?
        var personalizedFeed: LastWaveOnlineService.PersonalizedHomeFeed?
        var signature: String
        var seedTitle: String
        var becauseTracks: [Track]
        var updatedAt: Date
    }

    func saveHomeCache() {
        let snapshot = HomeCacheSnapshot(
            sections: cachedHomeSections,
            personalizedFeed: cachedPersonalizedFeed,
            signature: cachedPersonalizedSignature,
            seedTitle: cachedPersonalizedSeedTitle,
            becauseTracks: cachedPersonalizedTracks,
            updatedAt: cachedHomeUpdatedAt ?? Date()
        )
        let url = homeCacheURL
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private func loadHomeCache() {
        guard let data = try? Data(contentsOf: homeCacheURL),
              let snapshot = try? JSONDecoder().decode(HomeCacheSnapshot.self, from: data) else {
            return
        }
        self.cachedHomeSections = snapshot.sections
        self.cachedPersonalizedFeed = snapshot.personalizedFeed
        self.cachedPersonalizedSignature = snapshot.signature
        self.cachedPersonalizedSeedTitle = snapshot.seedTitle
        self.cachedPersonalizedTracks = snapshot.becauseTracks
        self.cachedHomeUpdatedAt = snapshot.updatedAt
    }
}
