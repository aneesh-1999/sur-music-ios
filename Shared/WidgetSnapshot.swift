import Foundation
import SwiftUI
import UIKit

struct SurWidgetTrackItem: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let videoId: String?
    let title: String
    let artist: String
    let artworkFileName: String?
}

struct SurWidgetSnapshot: Codable, Sendable {
    let nowPlaying: SurWidgetTrackItem?
    let isPlaying: Bool
    let accentRed: Double
    let accentGreen: Double
    let accentBlue: Double
    let quickPicks: [SurWidgetTrackItem]
    let updatedAt: Date

    var accentColor: Color {
        Color(red: accentRed, green: accentGreen, blue: accentBlue)
    }

    static let empty = SurWidgetSnapshot(
        nowPlaying: nil,
        isPlaying: false,
        accentRed: 124 / 255,
        accentGreen: 92 / 255,
        accentBlue: 255 / 255,
        quickPicks: [],
        updatedAt: Date()
    )
}

enum SurWidgetSnapshotStore {
    static let appGroupID = "group.com.aneesh.SurMusic"
    private static let snapshotFileName = "widget_snapshot.json"
    private static let artworkDirName = "widget_artwork"

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
    }

    private static var snapshotURL: URL? {
        containerURL?.appendingPathComponent(snapshotFileName)
    }

    private static var artworkDirectoryURL: URL? {
        guard let dir = containerURL?.appendingPathComponent(artworkDirName, isDirectory: true) else { return nil }
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func save(_ snapshot: SurWidgetSnapshot) {
        guard let url = snapshotURL,
              let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func load() -> SurWidgetSnapshot {
        guard let url = snapshotURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(SurWidgetSnapshot.self, from: data) else {
            return .empty
        }
        return decoded
    }

    static func artworkFileName(for key: String) -> String {
        let safe = key.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
        return "\(safe).jpg"
    }

    static func saveArtworkIfNeeded(data: Data, key: String) -> String? {
        guard let dir = artworkDirectoryURL else { return nil }
        let fileName = artworkFileName(for: key)
        let target = dir.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: target.path) {
            return fileName
        }
        guard let image = UIImage(data: data),
              let jpeg = downscaledJPEG(image: image, maxDimension: 220) else {
            return nil
        }
        try? jpeg.write(to: target, options: .atomic)
        return fileName
    }

    static func hasArtwork(for key: String) -> String? {
        guard let dir = artworkDirectoryURL else { return nil }
        let fileName = artworkFileName(for: key)
        let target = dir.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: target.path) ? fileName : nil
    }

    static func loadArtwork(fileName: String?) -> UIImage? {
        guard let fileName,
              let dir = artworkDirectoryURL else { return nil }
        let url = dir.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    private static func downscaledJPEG(image: UIImage, maxDimension: CGFloat) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxDimension / max(size.width, size.height))
        let targetSize = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: 0.78)
    }
}
