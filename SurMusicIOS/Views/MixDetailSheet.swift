import SwiftUI

/// Isolated BPM / Key / Automix pill so updates never re-render `NowPlayingSheet`.
struct NowPlayingMixBadge: View {
    let player: AudioPlayerEngine
    let onTap: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        let running = player.activeMix?.isRunning == true
        let automixOn = AppPreferences.shared.automixEnabled
        let labelText: String? = {
            if running, let mix = player.activeMix {
                if mix.plan.isBeatMatched, let bpm = mix.plan.oldBPM {
                    return "Automix · \(Int(bpm.rounded())) BPM"
                }
                return mix.plan.isAutomatic ? "Automixing..." : "Crossfading..."
            }
            if let badge = player.currentTrackAnalysis?.badgeText {
                return automixOn ? "Automix · \(badge)" : badge
            }
            if player.currentTrack != nil {
                return automixOn ? "Automix" : "BPM & Mix"
            }
            return nil
        }()

        if let labelText {
            Button(action: onTap) {
                HStack(spacing: 5) {
                    Image(systemName: running ? "waveform.path.ecg" : "metronome.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(running ? Color.surAccent : .white.opacity(0.85))
                    Text(labelText)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.9))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(.ultraThinMaterial.opacity(0.62), in: Capsule())
                .overlay(
                    Capsule().strokeBorder(running ? Color.surAccent.opacity(0.65) : .white.opacity(0.16), lineWidth: 0.8)
                )
                .opacity(running && !reduceMotion && pulse ? 0.65 : 1.0)
            }
            .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.94))
            .onAppear {
                if running && !reduceMotion {
                    withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                        pulse = true
                    }
                }
            }
            .onChange(of: running) { _, active in
                if active && !reduceMotion {
                    withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                        pulse = true
                    }
                } else {
                    pulse = false
                }
            }
        }
    }
}

struct MixDetailSheet: View {
    let player: AudioPlayerEngine
    @State private var preferences = AppPreferences.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: SurTokens.Spacing.md) {
                    currentTrackAnalysisCard

                    if let mix = player.activeMix {
                        liveMixSection(mix)
                    } else {
                        emptyMixCard
                    }

                    mixControlsCard
                }
                .padding(.horizontal, SurTokens.Spacing.page)
                .padding(.vertical, SurTokens.Spacing.md)
            }
            .background(Color.surSurfaceBackground)
            .navigationTitle("Automix & Beat Analysis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var currentTrackAnalysisCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("CURRENT TRACK")
                .font(.caption2.weight(.bold))
                .tracking(0.8)
                .foregroundStyle(.secondary)

            if let track = player.currentTrack {
                HStack(spacing: 12) {
                    ArtworkView(track: track, cornerRadius: 10)
                        .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title)
                            .font(.subheadline.weight(.bold))
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
            }

            HStack(spacing: 10) {
                metricBox(
                    icon: "metronome.fill",
                    title: "TEMPO",
                    value: player.currentTrackAnalysis?.bpm.map { String(format: "%.1f BPM", $0) } ?? "Listening..."
                )
                metricBox(
                    icon: "music.quarternote.3",
                    title: "KEY (CAMELOT)",
                    value: player.currentTrackAnalysis?.key?.shortLabel ?? "Analyzing..."
                )
            }
        }
        .padding(16)
        .background(SurTokens.Colors.surfaceElevated(colorScheme), in: RoundedRectangle(cornerRadius: SurTokens.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: SurTokens.Radius.card, style: .continuous)
                .strokeBorder(SurTokens.Colors.stroke(colorScheme), lineWidth: 0.7)
        )
    }

    private func metricBox(icon: String, title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.surAccent)
                Text(title)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(SurTokens.Colors.surfaceSubtle(colorScheme), in: RoundedRectangle(cornerRadius: SurTokens.Radius.md, style: .continuous))
    }

    private func liveMixSection(_ mix: ActiveMixStatus) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !mix.isRunning)) { ctx in
            let elapsed = mix.isRunning ? mix.elapsed(at: ctx.date) : mix.plan.length
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(mix.isRunning ? "LIVE TRANSITION" : "LAST TRANSITION")
                        .font(.caption2.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(mix.isRunning ? Color.surAccent : .secondary)
                    Spacer()
                    Text(outcomeLabel(mix.plan))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(mix.plan.isBeatMatched ? Color.surAccent : .secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.surAccent.opacity(0.14), in: Capsule())
                }

                mixSongRow(label: "Going out", track: mix.outgoing, tint: .pink, bpm: mix.plan.oldBPM, key: mix.plan.oldKey)
                mixSongRow(label: "Coming in", track: mix.incoming, tint: Color.surAccent, bpm: mix.plan.incomingDisplayedBPM(at: elapsed), key: mix.plan.newKey)

                // Dual-track Volume Curve Canvas
                VStack(alignment: .leading, spacing: 6) {
                    Text("Volume & Headroom Blend")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Canvas { context, size in
                        let steps = 48
                        var outPath = Path()
                        var inPath = Path()
                        for i in 0...steps {
                            let p = Double(i) / Double(steps)
                            let gains = mix.plan.volumes(at: p)
                            let x = CGFloat(p) * size.width
                            let yOut = size.height - CGFloat(gains.outgoing) * (size.height - 8) - 4
                            let yIn = size.height - CGFloat(gains.incoming) * (size.height - 8) - 4
                            if i == 0 {
                                outPath.move(to: CGPoint(x: x, y: yOut))
                                inPath.move(to: CGPoint(x: x, y: yIn))
                            } else {
                                outPath.addLine(to: CGPoint(x: x, y: yOut))
                                inPath.addLine(to: CGPoint(x: x, y: yIn))
                            }
                        }
                        context.stroke(outPath, with: .color(.pink.opacity(0.85)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                        context.stroke(inPath, with: .color(Color.surAccent), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))

                        if mix.isRunning && mix.plan.length > 0 {
                            let progress = min(max(elapsed / mix.plan.length, 0), 1)
                            let px = CGFloat(progress) * size.width
                            var head = Path()
                            head.move(to: CGPoint(x: px, y: 0))
                            head.addLine(to: CGPoint(x: px, y: size.height))
                            context.stroke(head, with: .color(.primary.opacity(0.6)), style: StrokeStyle(lineWidth: 1.4, dash: [3, 3]))
                        }
                    }
                    .frame(height: 82)
                    .padding(.vertical, 4)

                    Text(mixExplanation(mix.plan))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .background(SurTokens.Colors.surfaceElevated(colorScheme), in: RoundedRectangle(cornerRadius: SurTokens.Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: SurTokens.Radius.card, style: .continuous)
                    .strokeBorder(mix.isRunning ? Color.surAccent.opacity(0.4) : SurTokens.Colors.stroke(colorScheme), lineWidth: 0.8)
            )
        }
    }

    private func mixSongRow(label: String, track: Track, tint: Color, bpm: Double?, key: SongKey?) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(tint)
                .frame(width: 8, height: 8)
            ArtworkView(track: track, cornerRadius: 8)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(label.uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(tint)
                Text(track.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let bpm {
                    Text(String(format: "%.1f BPM", bpm))
                        .font(.caption.weight(.bold).monospacedDigit())
                }
                if let key {
                    Text(key.camelotCode)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var emptyMixCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform.path.ecg")
                .font(.title3)
                .foregroundStyle(Color.surAccent)
            VStack(alignment: .leading, spacing: 3) {
                Text("No Transition Yet")
                    .font(.subheadline.weight(.semibold))
                Text("When two songs blend with Automix or Crossfade, live BPM matching and Camelot key curves appear here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(SurTokens.Colors.surfaceElevated(colorScheme), in: RoundedRectangle(cornerRadius: SurTokens.Radius.card, style: .continuous))
    }

    private var mixControlsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: $preferences.automixEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Smart Automix (Beat & Key)")
                        .font(.subheadline.weight(.semibold))
                    Text("Aligns tempo within ±8% and adapts length to Camelot key compatibility")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Color.surAccent)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Base Crossfade")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text(preferences.crossfadeSeconds == 0 ? "Off" : "\(Int(preferences.crossfadeSeconds))s")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color.surAccent)
                }
                Slider(value: $preferences.crossfadeSeconds, in: 0...12, step: 1)
                    .tint(Color.surAccent)
            }
        }
        .padding(16)
        .background(SurTokens.Colors.surfaceElevated(colorScheme), in: RoundedRectangle(cornerRadius: SurTokens.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: SurTokens.Radius.card, style: .continuous)
                .strokeBorder(SurTokens.Colors.stroke(colorScheme), lineWidth: 0.7)
        )
    }

    private func outcomeLabel(_ plan: MixPlan) -> String {
        switch plan.outcome {
        case .matched(let bars): return "Beat Matched · \(bars) Bars"
        case .crossfade: return "Crossfade"
        case .temposApart: return "Tempos Apart"
        case .noBeat: return "Smooth Blend"
        case .unheard: return "Automix"
        }
    }

    private func mixExplanation(_ plan: MixPlan) -> String {
        var parts: [String] = []
        switch plan.outcome {
        case .matched(let bars):
            let pct = abs(plan.tempoRatio - 1.0) * 100.0
            if pct < 0.2 {
                parts.append("Matched across \(bars) bars (\(String(format: "%.1fs", plan.length))) at the same tempo.")
            } else {
                parts.append("Matched across \(bars) bars (\(String(format: "%.1fs", plan.length))); incoming tempo adjusted \(String(format: "%.1f%%", pct)) then glides smoothly back.")
            }
        case .temposApart:
            parts.append("Tempos are more than 8% apart, so both tracks keep their original speed.")
        case .noBeat:
            parts.append("Soft beatless blend over \(String(format: "%.1fs", plan.length)).")
        case .crossfade:
            parts.append("Equal-power crossfade over \(String(format: "%.1fs", plan.length)) with Bluetooth anti-clipping headroom.")
        case .unheard:
            parts.append("Smooth \(String(format: "%.1fs", plan.length)) blend while tracks finish analyzing.")
        }
        if let k1 = plan.oldKey, let k2 = plan.newKey {
            if plan.isHarmonicMatch {
                parts.append("Harmonic match: \(k1.camelotCode) → \(k2.camelotCode).")
            } else if plan.keysClash {
                parts.append("Keys clash (\(k1.camelotCode) → \(k2.camelotCode)) — kept transition concise.")
            } else {
                parts.append("Keys: \(k1.camelotCode) → \(k2.camelotCode).")
            }
        }
        return parts.joined(separator: " ")
    }
}
