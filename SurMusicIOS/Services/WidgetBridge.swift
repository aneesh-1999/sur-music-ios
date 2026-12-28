import Foundation
import SwiftUI
import UIKit
import WidgetKit

@MainActor
enum SurWidgetBridge {
    private static var lastSyncTask: Task<Void, Never>?

    static func sync(player: AudioPlayerEngine, library: MusicLibraryStore) {
        lastSyncTask?.cancel()
        let currentTrack = player.currentTrack
        let isPlaying = player.isPlaying
        let themeColor = AppPreferences.shared.accentTheme.color

        // Build Quick Picks from recentlyPlayed -> favorites -> library.tracks (up to 4 unique tracks)
        var picks: [Track] = []
        var seenKeys: Set<String> = []
        let favoriteTracks = library.tracks.filter(\.isFavorite)
        let candidates = library.recentlyPlayed + favoriteTracks + library.tracks
        for track in candidates {
            let key = track.videoId ?? track.id.uuidString
            if seenKeys.insert(key).inserted {
                picks.append(track)
                if picks.count >= 4 { break }
            }
        }

        lastSyncTask = Task {
            let nowItem: SurWidgetTrackItem?
            if let currentTrack {
                nowItem = await makeItem(for: currentTrack)
            } else {
                nowItem = nil
            }

            var pickItems: [SurWidgetTrackItem] = []
            for track in picks {
                if Task.isCancelled { return }
                pickItems.append(await makeItem(for: track))
            }

            guard !Task.isCancelled else { return }

            let uiColor = UIColor(themeColor)
            var r: CGFloat = 124 / 255
            var g: CGFloat = 92 / 255
            var b: CGFloat = 255 / 255
            var a: CGFloat = 1
            uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)

            let snapshot = SurWidgetSnapshot(
                nowPlaying: nowItem,
                isPlaying: isPlaying,
                accentRed: Double(r),
                accentGreen: Double(g),
                accentBlue: Double(b),
                quickPicks: pickItems,
                updatedAt: Date()
            )
            SurWidgetSnapshotStore.save(snapshot)
            WidgetCenter.shared.reloadAllTimelines()
            LiveActivityManager.shared.sync(track: currentTrack, isPlaying: isPlaying)
        }
    }

    private static func makeItem(for track: Track) async -> SurWidgetTrackItem {
        let key = track.videoId ?? track.id.uuidString
        var fileName = SurWidgetSnapshotStore.hasArtwork(for: key)

        if fileName == nil {
            if let data = track.artworkData {
                fileName = SurWidgetSnapshotStore.saveArtworkIfNeeded(data: data, key: key)
            } else if let url = track.artworkURL {
                if let (data, _) = try? await URLSession.shared.data(from: url) {
                    fileName = SurWidgetSnapshotStore.saveArtworkIfNeeded(data: data, key: key)
                }
            }
        }

        return SurWidgetTrackItem(
            id: track.id.uuidString,
            videoId: track.videoId,
            title: track.title,
            artist: track.artist,
            artworkFileName: fileName
        )
    }
}
