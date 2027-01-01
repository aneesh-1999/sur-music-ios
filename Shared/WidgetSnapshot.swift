import Foundation
import Security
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
    private static let keychainAccessGroup = "CL8V2D2TDU.com.aneesh.SurMusic.shared"
    private static let snapshotService = "com.aneesh.SurMusic.widget.snapshot"
    private static let artworkService = "com.aneesh.SurMusic.widget.artwork"
    private static let snapshotAccount = "current_snapshot"
    private static let snapshotFileName = "widget_snapshot.json"
    private static let artworkDirName = "widget_artwork"

    static var appGroupContainerURL: URL? {
        resolvedAppGroupIDs.lazy.compactMap {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }.first
    }

    /// Discovers the active App Group ID across SideStore/AltStore (`ALTAppGroups`),
    /// embedded provisioning profiles, and the default configured App Group.
    private static var resolvedAppGroupIDs: [String] {
        let own = Bundle.main.bundleURL
        let appURL = own.pathExtension == "appex"
            ? own.deletingLastPathComponent().deletingLastPathComponent()
            : own
        let altGroups = (Bundle(url: appURL)?.object(forInfoDictionaryKey: "ALTAppGroups") as? [String]) ?? []
        let profileData = [appURL, own].lazy.compactMap {
            try? Data(contentsOf: $0.appendingPathComponent("embedded.mobileprovision"))
        }.first
        let profileGroups = groupsInProvisioningProfile(profileData)
        let all = altGroups + profileGroups + [appGroupID]
        return all.filter { $0.hasPrefix(appGroupID) } + all.filter { !$0.hasPrefix(appGroupID) }
    }

    private static func groupsInProvisioningProfile(_ data: Data?) -> [String] {
        guard let data,
              let start = data.range(of: Data("<?xml".utf8))?.lowerBound,
              let end = data.range(of: Data("</plist>".utf8), in: start..<data.endIndex)?.upperBound,
              let plist = try? PropertyListSerialization.propertyList(from: data[start..<end], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else {
            return []
        }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
    }

    private static var snapshotURL: URL? {
        appGroupContainerURL?.appendingPathComponent(snapshotFileName)
    }

    private static var artworkDirectoryURL: URL? {
        guard let dir = appGroupContainerURL?.appendingPathComponent(artworkDirName, isDirectory: true) else { return nil }
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func save(_ snapshot: SurWidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        if let url = snapshotURL {
            try? data.write(to: url, options: .atomic)
        }
        saveKeychainData(data, service: snapshotService, account: snapshotAccount)
    }

    static func load() -> SurWidgetSnapshot {
        if let url = snapshotURL,
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(SurWidgetSnapshot.self, from: data) {
            return decoded
        }
        if let data = loadKeychainData(service: snapshotService, account: snapshotAccount),
           let decoded = try? JSONDecoder().decode(SurWidgetSnapshot.self, from: data) {
            return decoded
        }
        return .empty
    }

    static func artworkFileName(for key: String) -> String {
        let safe = key.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
        return "\(safe).jpg"
    }

    static func saveArtworkIfNeeded(data: Data, key: String) -> String? {
        let fileName = artworkFileName(for: key)

        if let dir = artworkDirectoryURL {
            let target = dir.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: target.path) {
                return fileName
            }
        } else if loadKeychainData(service: artworkService, account: fileName) != nil {
            return fileName
        }

        guard let image = UIImage(data: data),
              let jpeg = downscaledJPEG(image: image, maxDimension: 140) else {
            return nil
        }

        if let dir = artworkDirectoryURL {
            let target = dir.appendingPathComponent(fileName)
            try? jpeg.write(to: target, options: .atomic)
        }
        saveKeychainData(jpeg, service: artworkService, account: fileName)
        return fileName
    }

    static func hasArtwork(for key: String) -> String? {
        let fileName = artworkFileName(for: key)
        if let dir = artworkDirectoryURL {
            let target = dir.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: target.path) {
                return fileName
            }
        }
        if loadKeychainData(service: artworkService, account: fileName) != nil {
            return fileName
        }
        return nil
    }

    static func loadArtwork(fileName: String?) -> UIImage? {
        guard let fileName else { return nil }
        if let dir = artworkDirectoryURL {
            let url = dir.appendingPathComponent(fileName)
            if let data = try? Data(contentsOf: url), let img = UIImage(data: data) {
                return img
            }
        }
        if let data = loadKeychainData(service: artworkService, account: fileName) {
            return UIImage(data: data)
        }
        return nil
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
        return resized.jpegData(compressionQuality: 0.65)
    }

    // MARK: - Shared Keychain Bridge (works on Personal & Paid Apple Teams)

    private static func saveKeychainData(_ data: Data, service: String, account: String) {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: keychainAccessGroup
        ]
        SecItemDelete(baseQuery as CFDictionary)

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(addQuery as CFDictionary, nil)

        if status != errSecSuccess {
            // Fallback without explicit access group if simulator/environment lacks it
            let fallbackQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account
            ]
            SecItemDelete(fallbackQuery as CFDictionary)
            var fallbackAdd = fallbackQuery
            fallbackAdd[kSecValueData as String] = data
            fallbackAdd[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(fallbackAdd as CFDictionary, nil)
        }
    }

    private static func loadKeychainData(service: String, account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: keychainAccessGroup,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data {
            return data
        }

        let fallbackQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var fallbackResult: AnyObject?
        let fallbackStatus = SecItemCopyMatching(fallbackQuery as CFDictionary, &fallbackResult)
        if fallbackStatus == errSecSuccess, let data = fallbackResult as? Data {
            return data
        }
        return nil
    }
}
