import Foundation
import UIKit

/// Artist credit with optional YouTube Music browseId (e.g. "UC..." or "MPLA...").
struct TrackArtistRef: Codable, Hashable, Sendable {
    let name: String
    let id: String?
}

/// Represents a single audio track (local file or online LastWave/InnerTube stream).
struct Track: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let url: URL
    var videoId: String?
    var artworkURL: URL?
    var localFileURL: URL?
    var title: String
    var artist: String
    var artistId: String? = nil
    var artists: [TrackArtistRef] = []
    var album: String
    var albumArtist: String
    var genre: String
    var trackNumber: Int?
    var discNumber: Int?
    var year: Int?
    var duration: TimeInterval
    var artworkData: Data?
    var dateAdded: Date
    var lastPlayedAt: Date?
    var isFavorite: Bool
    var playCount: Int
    var wasDownloaded: Bool = false

    var isOnline: Bool {
        videoId != nil
    }

    var isDownloaded: Bool {
        if videoId == nil {
            return FileManager.default.fileExists(atPath: url.path)
        }
        guard let localFileURL else { return false }
        return FileManager.default.fileExists(atPath: localFileURL.path)
    }

    init(
        id: UUID = UUID(),
        url: URL,
        videoId: String? = nil,
        artworkURL: URL? = nil,
        localFileURL: URL? = nil,
        title: String,
        artist: String = "Unknown Artist",
        artistId: String? = nil,
        artists: [TrackArtistRef] = [],
        album: String = "Unknown Album",
        albumArtist: String = "",
        genre: String = "",
        trackNumber: Int? = nil,
        discNumber: Int? = nil,
        year: Int? = nil,
        duration: TimeInterval = 0,
        artworkData: Data? = nil,
        dateAdded: Date = Date(),
        lastPlayedAt: Date? = nil,
        isFavorite: Bool = false,
        playCount: Int = 0,
        wasDownloaded: Bool = false
    ) {
        self.id = id
        self.url = url
        self.videoId = videoId
        self.artworkURL = artworkURL
        self.localFileURL = localFileURL
        self.title = title
        self.artist = artist
        self.artistId = artistId
        self.artists = artists
        self.album = album
        self.albumArtist = albumArtist.isEmpty ? artist : albumArtist
        self.genre = genre
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.year = year
        self.duration = duration
        self.artworkData = artworkData
        self.dateAdded = dateAdded
        self.lastPlayedAt = lastPlayedAt
        self.isFavorite = isFavorite
        self.playCount = playCount
        self.wasDownloaded = wasDownloaded
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.url = try c.decode(URL.self, forKey: .url)
        self.videoId = try c.decodeIfPresent(String.self, forKey: .videoId)
        self.artworkURL = try c.decodeIfPresent(URL.self, forKey: .artworkURL)
        self.localFileURL = try c.decodeIfPresent(URL.self, forKey: .localFileURL)
        self.title = try c.decode(String.self, forKey: .title)
        self.artist = try c.decodeIfPresent(String.self, forKey: .artist) ?? "Unknown Artist"
        self.artistId = try c.decodeIfPresent(String.self, forKey: .artistId)
        self.artists = try c.decodeIfPresent([TrackArtistRef].self, forKey: .artists) ?? []
        self.album = try c.decodeIfPresent(String.self, forKey: .album) ?? "Unknown Album"
        self.albumArtist = try c.decodeIfPresent(String.self, forKey: .albumArtist) ?? self.artist
        self.genre = try c.decodeIfPresent(String.self, forKey: .genre) ?? ""
        self.trackNumber = try c.decodeIfPresent(Int.self, forKey: .trackNumber)
        self.discNumber = try c.decodeIfPresent(Int.self, forKey: .discNumber)
        self.year = try c.decodeIfPresent(Int.self, forKey: .year)
        self.duration = try c.decodeIfPresent(TimeInterval.self, forKey: .duration) ?? 0
        self.artworkData = try c.decodeIfPresent(Data.self, forKey: .artworkData)
        self.dateAdded = try c.decodeIfPresent(Date.self, forKey: .dateAdded) ?? Date()
        self.lastPlayedAt = try c.decodeIfPresent(Date.self, forKey: .lastPlayedAt)
        self.isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        self.playCount = try c.decodeIfPresent(Int.self, forKey: .playCount) ?? 0
        self.wasDownloaded = try c.decodeIfPresent(Bool.self, forKey: .wasDownloaded) ?? false
    }

    var formattedDuration: String {
        Self.formatTime(duration)
    }

    static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let totalSeconds = Int(seconds.rounded(.down))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}

/// Represents an album grouped from library tracks.
struct Album: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let artist: String
    let year: Int?
    let artworkData: Data?
    var artworkURL: URL? = nil
    let tracks: [Track]

    var totalDuration: TimeInterval {
        tracks.reduce(0) { $0 + $1.duration }
    }

    var formattedTotalDuration: String {
        let mins = Int(totalDuration / 60)
        return "\(tracks.count) \(tracks.count == 1 ? "song" : "songs"), \(mins) min"
    }
}

/// Represents an artist grouped from library tracks.
struct Artist: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let albums: [Album]
    let tracks: [Track]
}

/// Represents a user-created playlist.
struct Playlist: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var details: String
    var trackIDs: [UUID]
    var createdAt: Date
    var customArtworkData: Data?

    init(
        id: UUID = UUID(),
        name: String,
        details: String = "",
        trackIDs: [UUID] = [],
        createdAt: Date = Date(),
        customArtworkData: Data? = nil
    ) {
        self.id = id
        self.name = name
        self.details = details
        self.trackIDs = trackIDs
        self.createdAt = createdAt
        self.customArtworkData = customArtworkData
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.details = try c.decodeIfPresent(String.self, forKey: .details) ?? ""
        self.trackIDs = try c.decodeIfPresent([UUID].self, forKey: .trackIDs) ?? []
        self.createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        self.customArtworkData = try c.decodeIfPresent(Data.self, forKey: .customArtworkData)
    }
}

/// Sidebar navigation destinations matching Apple Music macOS.
enum SidebarItem: Hashable, Sendable {
    case onlineBrowse
    case onlineRadio
    case onlineSearch
    case recentlyAdded
    case history
    case stats
    case artists
    case albums
    case songs
    case favorites
    case downloaded
    case playlist(UUID)
    case settings
}

/// Playback repeat modes.
enum RepeatMode: String, Codable, CaseIterable, Sendable {
    case off
    case all
    case one

    var systemImage: String {
        switch self {
        case .off, .all: return "repeat"
        case .one: return "repeat.1"
        }
    }
}

/// Helper to cache/decode UIImage from artwork Data.
enum ArtworkCache {
    static func image(from data: Data?) -> UIImage? {
        guard let data else { return nil }
        return UIImage(data: data)
    }
}
