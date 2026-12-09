import SwiftUI

/// Apple Music-style seek bar (thin rounded pill that thickens while scrubbing),
/// with optional wavy animation when enabled in Settings.
struct WavySeekBar: View {
    let currentTime: TimeInterval
    let duration: TimeInterval
    let isPlaying: Bool
    let palette: ArtworkPalette
    var onBeginScrub: () -> Void
    var onEndScrub: (TimeInterval) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDragging = false
    @State private var dragFraction: Double?
    @State private var pendingSeekTime: TimeInterval?
    @State private var pendingClearTask: Task<Void, Never>?
    @State private var reachedEndEdge: Bool = false

    private var activeFraction: Double {
        if let dragFraction { return dragFraction }
        guard duration > 0 else { return 0 }
        return min(1, max(0, currentTime / duration))
    }

    private var useWavyBar: Bool {
        AppPreferences.shared.wavySeekBarEnabled && !reduceMotion
    }

    var body: some View {
        VStack(spacing: 7) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let height = geo.size.height
                let midY = height / 2
                let thumbX = width * activeFraction

                Group {
                    if useWavyBar {
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying || isDragging)) { context in
                            let phase = (isPlaying && !isDragging) ? context.date.timeIntervalSinceReferenceDate * 3.4 : 0

                            Canvas { ctx, size in
                                var bgPath = Path()
                                bgPath.move(to: CGPoint(x: thumbX, y: midY))
                                bgPath.addLine(to: CGPoint(x: size.width, y: midY))
                                ctx.stroke(bgPath, with: .color(.white.opacity(0.24)), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))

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
                    } else {
                        // Apple Music style thin rounded bar that thickens while touched
                        let barHeight: CGFloat = isDragging ? 12 : 6
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(0.24))
                                .frame(width: width, height: barHeight)

                            Capsule()
                                .fill(Color.white.opacity(isDragging ? 1.0 : 0.86))
                                .frame(width: max(barHeight, thumbX), height: barHeight)
                        }
                        .frame(width: width, height: height, alignment: .center)
                        .animation(
                            reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.24, dampingFraction: 0.78),
                            value: isDragging
                        )
                    }
                }
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !isDragging {
                                pendingClearTask?.cancel()
                                pendingSeekTime = nil
                                isDragging = true
                                reachedEndEdge = false
                                Haptics.selection()
                                onBeginScrub()
                            }
                            let nextFraction = min(1, max(0, value.location.x / width))
                            let atEnd = nextFraction <= 0.001 || nextFraction >= 0.999
                            if atEnd && !reachedEndEdge {
                                Haptics.medium()
                            }
                            reachedEndEdge = atEnd
                            dragFraction = nextFraction
                        }
                        .onEnded { value in
                            let finalFraction = min(1, max(0, value.location.x / width))
                            let targetTime = finalFraction * max(0, duration)
                            dragFraction = finalFraction
                            pendingSeekTime = targetTime
                            isDragging = false
                            reachedEndEdge = false
                            Haptics.light()
                            onEndScrub(targetTime)

                            pendingClearTask?.cancel()
                            pendingClearTask = Task {
                                try? await Task.sleep(nanoseconds: 450_000_000)
                                guard !Task.isCancelled else { return }
                                pendingSeekTime = nil
                                dragFraction = nil
                            }
                        }
                )
            }
            .frame(height: 24)
            .onChange(of: currentTime) { _, newTime in
                guard !isDragging, let target = pendingSeekTime else { return }
                if abs(newTime - target) < 0.6 {
                    pendingClearTask?.cancel()
                    pendingSeekTime = nil
                    dragFraction = nil
                }
            }

            HStack {
                Text(formatTime(activeFraction * duration))
                Spacer()
                Text("-\(formatTime(max(0, duration - activeFraction * duration)))")
            }
            .font(.caption.monospacedDigit().weight(.medium))
            .foregroundStyle(isDragging ? .white : .white.opacity(0.76))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
