import ActivityKit
import Foundation
import SwiftUI
import UIKit

@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()
    private var currentActivity: Activity<SurPlaybackActivityAttributes>?

    private init() {}

    func sync(track: Track?, isPlaying: Bool, lyricLine: String? = nil) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        guard let track else {
            endAll()
            return
        }

        let key = track.videoId ?? track.id.uuidString
        let artworkFile = SurWidgetSnapshotStore.hasArtwork(for: key)
        let uiColor = UIColor(AppPreferences.shared.accentTheme.color)
        var r: CGFloat = 124 / 255
        var g: CGFloat = 92 / 255
        var b: CGFloat = 255 / 255
        var a: CGFloat = 1
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)

        let state = SurPlaybackActivityAttributes.ContentState(
            trackID: key,
            title: track.title,
            artist: track.artist,
            isPlaying: isPlaying,
            accentRed: Double(r),
            accentGreen: Double(g),
            accentBlue: Double(b),
            artworkFileName: artworkFile,
            lyricLine: lyricLine
        )

        if let existing = currentActivity ?? Activity<SurPlaybackActivityAttributes>.activities.first {
            currentActivity = existing
            Task {
                await existing.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(60 * 30)))
            }
        } else if isPlaying {
            let attributes = SurPlaybackActivityAttributes(appName: "Sur Music")
            do {
                currentActivity = try Activity.request(
                    attributes: attributes,
                    content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(60 * 30)),
                    pushType: nil
                )
            } catch {
                // Live Activity request can fail if the app is backgrounded or disabled by user.
            }
        }
    }

    func endAll() {
        currentActivity = nil
        for activity in Activity<SurPlaybackActivityAttributes>.activities {
            Task {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
