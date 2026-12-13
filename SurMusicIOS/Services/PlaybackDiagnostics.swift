import Foundation
import Observation

/// Human-readable classification of stream resolution and playback failures.
enum PlaybackFailureKind: String, Codable, Sendable, Equatable {
    case botCheck
    case rateLimit
    case regionRestricted
    case ageRestricted
    case unavailable
    case loginRequired
    case network
    case timeout
    case noStream
    case unknown

    var shortBadge: String {
        switch self {
        case .botCheck: return "Bot check"
        case .rateLimit: return "Rate limit"
        case .regionRestricted: return "Region locked"
        case .ageRestricted: return "Age restricted"
        case .unavailable: return "Unavailable"
        case .loginRequired: return "Sign-in required"
        case .network: return "Network"
        case .timeout: return "Timed out"
        case .noStream: return "No stream"
        case .unknown: return "Playback error"
        }
    }

    var userMessage: String {
        switch self {
        case .botCheck:
            return "YouTube requested a bot check. Sign in to YouTube Music in Settings or try again shortly."
        case .rateLimit:
            return "Rate limited by YouTube (HTTP 429). Cooling down briefly before retrying."
        case .regionRestricted:
            return "This track is not available in your region."
        case .ageRestricted:
            return "Age-restricted track. Sign in to YouTube Music in Settings to play it."
        case .unavailable:
            return "This track is unavailable or was removed."
        case .loginRequired:
            return "YouTube Music sign-in is required to play this track."
        case .network:
            return "Network error while loading audio. Check your connection and retry."
        case .timeout:
            return "Stream resolution timed out. Tap Retry to try again."
        case .noStream:
            return "No playable audio stream was returned for this track."
        case .unknown:
            return "Could not play this track."
        }
    }

    var symbolName: String {
        switch self {
        case .botCheck: return "shield.lefthalf.filled.trianglebadge.exclamationmark"
        case .rateLimit: return "hourglass.circle.fill"
        case .regionRestricted: return "globe.badge.chevron.backward"
        case .ageRestricted: return "person.crop.circle.badge.exclamationmark"
        case .unavailable: return "music.note.slash"
        case .loginRequired: return "person.badge.key.fill"
        case .network: return "wifi.exclamationmark"
        case .timeout: return "clock.badge.exclamationmark"
        case .noStream, .unknown: return "exclamationmark.triangle.fill"
        }
    }

    static func classify(
        status: String? = nil,
        reason: String? = nil,
        httpStatus: Int? = nil,
        error: Error? = nil
    ) -> PlaybackFailureKind {
        if httpStatus == 429 { return .rateLimit }
        if let urlError = error as? URLError {
            if urlError.code == .timedOut { return .timeout }
            return .network
        }

        let upperStatus = (status ?? "").uppercased()
        let lowerReason = (reason ?? error?.localizedDescription ?? "").lowercased()

        if lowerReason.contains("429") || lowerReason.contains("too many requests") || lowerReason.contains("rate limit") {
            return .rateLimit
        }
        if lowerReason.contains("not a bot") || lowerReason.contains("confirm you") || lowerReason.contains("botguard") || lowerReason.contains("captcha") {
            return .botCheck
        }
        if upperStatus == "AGE_CHECK_REQUIRED" || lowerReason.contains("age-restricted") || lowerReason.contains("age restricted") || lowerReason.contains("confirm your age") || lowerReason.contains("inappropriate for some users") {
            return .ageRestricted
        }
        if lowerReason.contains("country") || lowerReason.contains("region") || lowerReason.contains("not available in your") || lowerReason.contains("geo") {
            return .regionRestricted
        }
        if upperStatus == "LOGIN_REQUIRED" || lowerReason.contains("sign in") || lowerReason.contains("login required") || lowerReason.contains("members only") || lowerReason.contains("premium") {
            return .loginRequired
        }
        if upperStatus == "ERROR" || lowerReason.contains("unavailable") || lowerReason.contains("private video") || lowerReason.contains("removed") || lowerReason.contains("copyright") || lowerReason.contains("terminated") {
            return .unavailable
        }
        if lowerReason.contains("timed out") || lowerReason.contains("timeout") {
            return .timeout
        }
        if lowerReason.contains("offline") || lowerReason.contains("internet") || lowerReason.contains("network") || lowerReason.contains("connection") {
            return .network
        }
        if lowerReason.contains("no playable") || lowerReason.contains("no stream") {
            return .noStream
        }
        return .unknown
    }
}

/// One client or fallback attempt during track stream resolution.
struct StreamAttemptEntry: Identifiable, Codable, Sendable {
    let id: UUID
    let timestamp: Date
    let source: String
    let outcome: String // "ok", "skipped", "failed"
    let failureKind: PlaybackFailureKind?
    let httpStatus: Int?
    let detail: String
    let durationMs: Int

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        source: String,
        outcome: String,
        failureKind: PlaybackFailureKind? = nil,
        httpStatus: Int? = nil,
        detail: String,
        durationMs: Int = 0
    ) {
        self.id = id
        self.timestamp = timestamp
        self.source = source
        self.outcome = outcome
        self.failureKind = failureKind
        self.httpStatus = httpStatus
        self.detail = detail
        self.durationMs = durationMs
    }
}

/// Full resolution attempt log for one song playback request.
struct SongPlaybackReport: Identifiable, Codable, Sendable {
    let id: UUID
    let startedAt: Date
    let videoId: String
    let title: String
    let artist: String
    let signedIn: Bool
    let attempts: [StreamAttemptEntry]
    let succeeded: Bool
    let resolvedSource: String?
    let failureKind: PlaybackFailureKind?
    let failureSummary: String?
    let totalMs: Int

    init(
        id: UUID = UUID(),
        startedAt: Date = Date(),
        videoId: String,
        title: String,
        artist: String,
        signedIn: Bool,
        attempts: [StreamAttemptEntry],
        succeeded: Bool,
        resolvedSource: String? = nil,
        failureKind: PlaybackFailureKind? = nil,
        failureSummary: String? = nil,
        totalMs: Int
    ) {
        self.id = id
        self.startedAt = startedAt
        self.videoId = videoId
        self.title = title
        self.artist = artist
        self.signedIn = signedIn
        self.attempts = attempts
        self.succeeded = succeeded
        self.resolvedSource = resolvedSource
        self.failureKind = failureKind
        self.failureSummary = failureSummary
        self.totalMs = totalMs
    }
}

/// Banner model shown in the player UI when stream resolution or playback fails.
struct PlaybackFailureBanner: Identifiable, Equatable, Sendable {
    let id: UUID
    let trackTitle: String
    let videoId: String
    let kind: PlaybackFailureKind
    let message: String
    let technicalDetail: String
    let timestamp: Date

    init(
        id: UUID = UUID(),
        trackTitle: String,
        videoId: String,
        kind: PlaybackFailureKind,
        message: String? = nil,
        technicalDetail: String,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.trackTitle = trackTitle
        self.videoId = videoId
        self.kind = kind
        self.message = message ?? kind.userMessage
        self.technicalDetail = technicalDetail
        self.timestamp = timestamp
    }
}

/// Stores per-song attempt logs and the current readable playback failure banner.
@MainActor
@Observable
final class PlaybackDiagnosticsStore {
    static let shared = PlaybackDiagnosticsStore()

    private(set) var recentReports: [SongPlaybackReport] = []
    var activeBanner: PlaybackFailureBanner?

    private let maxReports = 30

    private init() {}

    func record(_ report: SongPlaybackReport) {
        recentReports.insert(report, at: 0)
        if recentReports.count > maxReports {
            recentReports.removeLast(recentReports.count - maxReports)
        }
        if report.succeeded {
            if activeBanner?.videoId == report.videoId {
                activeBanner = nil
            }
        }
    }

    func showFailure(
        trackTitle: String,
        videoId: String,
        kind: PlaybackFailureKind,
        detail: String
    ) {
        activeBanner = PlaybackFailureBanner(
            trackTitle: trackTitle,
            videoId: videoId,
            kind: kind,
            technicalDetail: detail
        )
    }

    func clearBanner() {
        activeBanner = nil
    }

    func latestReport(for videoId: String) -> SongPlaybackReport? {
        recentReports.first { $0.videoId == videoId }
    }

    /// Formats a sanitized plain-text diagnostics report safe to copy/share (never includes cookies or tokens).
    func formattedReport(platform: String) -> String {
        let iso = ISO8601DateFormatter()
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString

        var lines: [String] = []
        lines.append("Sur Music Playback Diagnostics")
        lines.append("Platform: \(platform) (\(osVersion))")
        lines.append("App Version: \(appVersion) (\(buildNumber))")
        lines.append("Generated: \(iso.string(from: Date()))")
        lines.append("Recorded Tracks: \(recentReports.count)")
        lines.append("")

        if recentReports.isEmpty {
            lines.append("No playback attempts recorded in this session yet.")
            return lines.joined(separator: "\n")
        }

        for (index, report) in recentReports.prefix(15).enumerated() {
            let statusLabel = report.succeeded
                ? "OK via \(report.resolvedSource ?? "unknown")"
                : "FAILED (\(report.failureKind?.shortBadge ?? "unknown"))"
            lines.append("[\(index + 1)] \(iso.string(from: report.startedAt)) | \(report.title) — \(report.artist)")
            lines.append("    videoId=\(report.videoId) signedIn=\(report.signedIn) total=\(report.totalMs)ms result=\(statusLabel)")
            if let summary = report.failureSummary, !summary.isEmpty {
                lines.append("    summary: \(summary)")
            }
            for attempt in report.attempts {
                let codePart = attempt.httpStatus.map { " http=\($0)" } ?? ""
                let kindPart = attempt.failureKind.map { " kind=\($0.rawValue)" } ?? ""
                lines.append("    - \(attempt.source): \(attempt.outcome) (\(attempt.durationMs)ms)\(codePart)\(kindPart) | \(attempt.detail)")
            }
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }
}
