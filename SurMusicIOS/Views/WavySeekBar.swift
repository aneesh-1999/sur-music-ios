import SwiftUI

/// LastWave-inspired 3-layer rolling sine-wave progress bar.
/// Waves roll smoothly while playing and flatten cleanly when paused or scrubbing.
struct WavySeekBar: View {
    let currentTime: TimeInterval
    let duration: TimeInterval
    let isPlaying: Bool
    let palette: ArtworkPalette
    var onBeginScrub: () -> Void
    var onEndScrub: (TimeInterval) -> Void

    @State private var isDragging = false
    @State private var dragFraction: Double?

    private var activeFraction: Double {
        if let dragFraction { return dragFraction }
        guard duration > 0 else { return 0 }
        return min(1, max(0, currentTime / duration))
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let height = geo.size.height
                let midY = height / 2
                let thumbX = width * activeFraction

                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying || isDragging)) { context in
                    let phase = (isPlaying && !isDragging) ? context.date.timeIntervalSinceReferenceDate * 3.4 : 0

                    Canvas { ctx, size in
                        // Unplayed track
                        var bgPath = Path()
                        bgPath.move(to: CGPoint(x: thumbX, y: midY))
                        bgPath.addLine(to: CGPoint(x: size.width, y: midY))
                        ctx.stroke(bgPath, with: .color(.white.opacity(0.24)), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))

                        // Played wavy layers (3 layered rolling waves when playing, flat when paused)
                        let amplitude: Double = (isPlaying && !isDragging) ? 3.2 : 0.0
                        let step: Double = 3.0

                        func drawWave(ampScale: Double, freq: Double, phaseShift: Double, widthLine: CGFloat, color: Color) {
                            var path = Path()
                            let endX = max(0, thumbX)
                            var x: Double = 0
                            while x <= endX {
                                let edgeFade = min(1.0, min(x / 14.0, max(0.0, (endX - x) / 14.0)))
                                let y = midY + sin((x * freq) - phase + phaseShift) * amplitude * ampScale * edgeFade
                                if x == 0 {
                                    path.move(to: CGPoint(x: x, y: y))
                                } else {
                                    path.addLine(to: CGPoint(x: x, y: y))
                                }
                                x += step
                            }
                            if endX > 0 {
                                path.addLine(to: CGPoint(x: endX, y: midY))
                            }
                            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: widthLine, lineCap: .round, lineJoin: .round))
                        }

                        drawWave(ampScale: 1.0, freq: 0.11, phaseShift: 1.8, widthLine: 2.5, color: palette.tertiary.opacity(0.45))
                        drawWave(ampScale: 0.85, freq: 0.14, phaseShift: 0.9, widthLine: 3.0, color: palette.secondary.opacity(0.72))
                        drawWave(ampScale: 0.7, freq: 0.17, phaseShift: 0.0, widthLine: 3.8, color: palette.primary)
                    }
                }
                .overlay(alignment: .leading) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: isDragging ? 18 : 13, height: isDragging ? 18 : 13)
                        .shadow(color: palette.primary.opacity(0.6), radius: 6)
                        .offset(x: max(0, min(width - (isDragging ? 18 : 13), thumbX - (isDragging ? 9 : 6.5))))
                        .animation(.spring(response: 0.2, dampingFraction: 0.75), value: isDragging)
                }
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !isDragging {
                                isDragging = true
                                Haptics.selection()
                                onBeginScrub()
                            }
                            dragFraction = min(1, max(0, value.location.x / width))
                        }
                        .onEnded { value in
                            let finalFraction = min(1, max(0, value.location.x / width))
                            let targetTime = finalFraction * max(0, duration)
                            dragFraction = nil
                            isDragging = false
                            Haptics.light()
                            onEndScrub(targetTime)
                        }
                )
            }
            .frame(height: 28)

            HStack {
                Text(formatTime(activeFraction * duration))
                Spacer()
                Text("-\(formatTime(max(0, duration - activeFraction * duration)))")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.72))
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
