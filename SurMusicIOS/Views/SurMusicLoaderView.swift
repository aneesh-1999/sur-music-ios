import SwiftUI

/// Logo-free orbital Liquid Glass sonic ring & 5-bar equalizer loader.
struct SurMusicLoaderView: View {
    var title: String = "Loading..."
    var compact: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rotation: Double = 0
    @State private var pulse: Bool = false

    var body: some View {
        VStack(spacing: compact ? 10 : 16) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: compact ? 2.5 : 3.5)
                    .frame(width: compact ? 38 : 62, height: compact ? 38 : 62)

                Circle()
                    .trim(from: 0.08, to: 0.72)
                    .stroke(
                        AngularGradient(
                            colors: [Color.surAccent.opacity(0.05), Color.surAccent, Color.surAccent.opacity(0.35)],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: compact ? 2.5 : 3.5, lineCap: .round)
                    )
                    .frame(width: compact ? 38 : 62, height: compact ? 38 : 62)
                    .rotationEffect(.degrees(rotation))

                HStack(spacing: compact ? 2.5 : 3.5) {
                    ForEach(0..<5, id: \.self) { idx in
                        let base: CGFloat = [0.45, 0.85, 1.0, 0.75, 0.5][idx]
                        Capsule()
                            .fill(Color.surAccent)
                            .frame(
                                width: compact ? 2.5 : 3.5,
                                height: (compact ? 14 : 22) * (pulse ? base : (1.15 - base * 0.6))
                            )
                            .animation(
                                .easeInOut(duration: 0.55 + Double(idx) * 0.08)
                                .repeatForever(autoreverses: true),
                                value: pulse
                            )
                    }
                }
            }
            .padding(compact ? 8 : 14)
            .liquidGlass(cornerRadius: compact ? 22 : 34)

            if !title.isEmpty {
                Text(title)
                    .font(compact ? .caption.weight(.medium) : .subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                rotation = 360
            }
            pulse = true
        }
    }
}

struct ShimmerSkeletonRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shimmer = false

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(shimmer ? 0.14 : 0.06))
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.primary.opacity(shimmer ? 0.14 : 0.06))
                    .frame(width: 170, height: 13)
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.primary.opacity(shimmer ? 0.10 : 0.05))
                    .frame(width: 115, height: 10)
            }
            Spacer()
        }
        .padding(.vertical, 6)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true)) {
                shimmer = true
            }
        }
    }
}
