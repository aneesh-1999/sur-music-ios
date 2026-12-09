import SwiftUI
import UIKit

struct ArtworkPalette: Equatable, Sendable {
    let primary: Color
    let secondary: Color
    let tertiary: Color

    static let fallback = ArtworkPalette(
        primary: Color(red: 124 / 255, green: 92 / 255, blue: 255 / 255),
        secondary: Color(red: 0 / 255, green: 210 / 255, blue: 184 / 255),
        tertiary: Color(red: 255 / 255, green: 107 / 255, blue: 53 / 255)
    )
}

actor ArtworkPaletteExtractor {
    static let shared = ArtworkPaletteExtractor()
    private var cache: [String: ArtworkPalette] = [:]

    func palette(for track: Track) async -> ArtworkPalette {
        let key = track.videoId ?? track.id.uuidString
        if let hit = cache[key] { return hit }

        var image: UIImage?
        if let data = track.artworkData {
            image = UIImage(data: data)
        } else if let url = track.artworkURL {
            image = await RemoteArtworkCache.shared.image(for: url)
        }

        guard let uiImage = image else {
            return .fallback
        }

        let extracted = Self.extractColors(from: uiImage)
        cache[key] = extracted
        return extracted
    }

    private static func extractColors(from image: UIImage) -> ArtworkPalette {
        let size = CGSize(width: 24, height: 24)
        UIGraphicsBeginImageContextWithOptions(size, true, 1)
        image.draw(in: CGRect(origin: .zero, size: size))
        let scaled = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()

        guard let cgImage = scaled?.cgImage,
              let dataProvider = cgImage.dataProvider,
              let pixelData = dataProvider.data,
              let ptr = CFDataGetBytePtr(pixelData) else {
            return .fallback
        }

        let bytesPerPixel = cgImage.bitsPerPixel / 8
        let width = cgImage.width
        let height = cgImage.height
        let bytesPerRow = cgImage.bytesPerRow

        struct ColorBucket {
            var rSum: Double = 0
            var gSum: Double = 0
            var bSum: Double = 0
            var count: Int = 0
            var score: Double = 0
        }

        var buckets: [Int: ColorBucket] = [:]
        for y in 0..<height {
            for x in 0..<width {
                let offset = y * bytesPerRow + x * bytesPerPixel
                let r = Double(ptr[offset]) / 255.0
                let g = Double(ptr[offset + 1]) / 255.0
                let b = Double(ptr[offset + 2]) / 255.0

                let maxC = max(r, max(g, b))
                let minC = min(r, min(g, b))
                let sat = maxC > 0 ? (maxC - minC) / maxC : 0
                let lum = 0.299 * r + 0.587 * g + 0.114 * b

                // Prefer rich, luminous colors over muddy blacks or pure whites
                guard lum > 0.12 && lum < 0.92 else { continue }
                let bucketKey = (Int(r * 4) << 8) | (Int(g * 4) << 4) | Int(b * 4)
                var bucket = buckets[bucketKey] ?? ColorBucket()
                bucket.rSum += r
                bucket.gSum += g
                bucket.bSum += b
                bucket.count += 1
                bucket.score += (1.0 + sat * 2.5)
                buckets[bucketKey] = bucket
            }
        }

        let sorted = buckets.values.sorted { $0.score > $1.score }
        func colorAt(_ idx: Int, fallback: Color) -> Color {
            guard sorted.indices.contains(idx), sorted[idx].count > 0 else { return fallback }
            let b = sorted[idx]
            let count = Double(b.count)
            // Lift brightness slightly so it glows nicely on dark surfaces
            let r = min(1.0, (b.rSum / count) * 1.12)
            let g = min(1.0, (b.gSum / count) * 1.12)
            let bl = min(1.0, (b.bSum / count) * 1.12)
            return Color(red: r, green: g, blue: bl)
        }

        let p = colorAt(0, fallback: ArtworkPalette.fallback.primary)
        let s = colorAt(1, fallback: p.opacity(0.85))
        let t = colorAt(2, fallback: ArtworkPalette.fallback.tertiary)
        return ArtworkPalette(primary: p, secondary: s, tertiary: t)
    }
}

/// LastWave-inspired fluid artwork backdrop with slow-drifting luminous color orbs.
struct FluidArtworkBackdrop: View {
    let track: Track
    let palette: ArtworkPalette
    let isPlaying: Bool
    var isLyricsActive: Bool = false
    var isTransitioning: Bool = false
    var canvasURL: URL?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack {
                Color.black

                TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: !isPlaying || isTransitioning || reduceMotion)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate * 0.22
                    let driftX = CGFloat(sin(t * 0.65) * 22.0)
                    let driftY = CGFloat(cos(t * 0.5) * 26.0)
                    let artScale = CGFloat(1.42 + 0.06 * sin(t * 0.4))
                    let artRotation = Double(sin(t * 0.35) * 6.0)

                    ZStack {
                        ArtworkView(track: track, cornerRadius: 0)
                            .frame(width: w, height: h)
                            .clipped()
                            .scaleEffect(artScale)
                            .rotationEffect(.degrees(artRotation))
                            .offset(x: driftX, y: driftY)
                            .blur(radius: isLyricsActive ? 46 : 64)
                            .opacity(isLyricsActive ? 0.85 : 0.65)
                            .clipped()

                        Circle()
                            .fill(palette.primary.opacity(0.45))
                            .frame(width: w * 0.9, height: w * 0.9)
                            .position(
                                x: w * (0.3 + 0.25 * cos(t)),
                                y: h * (0.25 + 0.14 * sin(t * 0.9))
                            )
                            .blur(radius: 85)

                        Circle()
                            .fill(palette.secondary.opacity(0.35))
                            .frame(width: w * 0.8, height: w * 0.8)
                            .position(
                                x: w * (0.72 + 0.2 * sin(t * 0.8)),
                                y: h * (0.55 + 0.16 * cos(t * 0.7))
                            )
                            .blur(radius: 90)

                        Circle()
                            .fill(palette.tertiary.opacity(0.28))
                            .frame(width: w * 0.7, height: w * 0.7)
                            .position(
                                x: w * (0.45 + 0.22 * sin(t * 1.1)),
                                y: h * (0.82 + 0.1 * cos(t))
                            )
                            .blur(radius: 95)
                    }
                    .drawingGroup()
                }

                if let canvasURL {
                    CanvasMotionView(url: canvasURL)
                        .frame(width: w, height: h)
                        .clipped()
                        .blur(radius: isLyricsActive ? 18 : 0)
                        .opacity(isLyricsActive ? 0.72 : 0.45)
                }

                LinearGradient(
                    colors: isLyricsActive
                        ? [.black.opacity(0.22), .black.opacity(0.30), .black.opacity(0.55)]
                        : [.black.opacity(0.18), .black.opacity(0.42), .black.opacity(0.76)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .animation(.easeInOut(duration: 0.65), value: palette)
    }
}

/// Tactile spring press scale conforming to LastWave ExpressiveMotion.
struct SurPressScaleButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.95

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                if configuration.isPressed {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.surAccent.opacity(0.14))
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .shadow(
                color: configuration.isPressed ? Color.surAccent.opacity(0.22) : .clear,
                radius: configuration.isPressed ? 10 : 0,
                y: 2
            )
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}
