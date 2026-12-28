import ActivityKit
import Foundation
import SwiftUI

struct SurPlaybackActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let trackID: String
        let title: String
        let artist: String
        let isPlaying: Bool
        let accentRed: Double
        let accentGreen: Double
        let accentBlue: Double
        let artworkFileName: String?
        let lyricLine: String?

        var accentColor: Color {
            Color(red: accentRed, green: accentGreen, blue: accentBlue)
        }
    }

    let appName: String
}
