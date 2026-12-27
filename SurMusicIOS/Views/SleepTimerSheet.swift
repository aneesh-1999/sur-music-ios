import SwiftUI

struct SleepTimerSheet: View {
    @Bindable var player: AudioPlayerEngine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var customMinutes: Int = 20

    private let presets: [Int] = [5, 10, 15, 30, 45, 60]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: SurTokens.Spacing.md) {
                    if player.isSleepTimerActive {
                        activeTimerCard
                    }

                    // Preset durations
                    VStack(spacing: 0) {
                        ForEach(Array(presets.enumerated()), id: \.element) { idx, mins in
                            Button {
                                Haptics.selection()
                                player.setSleepTimer(minutes: mins)
                                dismiss()
                            } label: {
                                HStack {
                                    Image(systemName: "clock")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(Color.surAccent)
                                        .frame(width: 28)
                                    Text("\(mins) Minutes")
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if idx < presets.count - 1 {
                                Divider().padding(.leading, 56)
                            }
                        }

                        Divider().padding(.leading, 56)

                        Button {
                            Haptics.selection()
                            player.setStopAfterCurrentTrack()
                            dismiss()
                        } label: {
                            HStack {
                                Image(systemName: "music.note")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(Color.surAccent)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("End of Current Track")
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text("Pause automatically when this song finishes")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if player.stopAfterCurrentTrack {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(Color.surAccent)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .background(SurTokens.Colors.surfaceElevated(colorScheme), in: RoundedRectangle(cornerRadius: SurTokens.Radius.card, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: SurTokens.Radius.card, style: .continuous)
                            .strokeBorder(SurTokens.Colors.stroke(colorScheme), lineWidth: 0.7)
                    )

                    // Custom duration
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Custom Timer")
                                .font(.subheadline.weight(.semibold))
                            Text("\(customMinutes) min")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Stepper("", value: $customMinutes, in: 1...180, step: 5)
                            .labelsHidden()
                        Button {
                            Haptics.selection()
                            player.setSleepTimer(minutes: customMinutes)
                            dismiss()
                        } label: {
                            Text("Start")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color.surAccent, in: Capsule())
                        }
                        .buttonStyle(SurPressScaleButtonStyle())
                    }
                    .padding(16)
                    .background(SurTokens.Colors.surfaceElevated(colorScheme), in: RoundedRectangle(cornerRadius: SurTokens.Radius.card, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: SurTokens.Radius.card, style: .continuous)
                            .strokeBorder(SurTokens.Colors.stroke(colorScheme), lineWidth: 0.7)
                    )
                }
                .padding(.horizontal, SurTokens.Spacing.page)
                .padding(.vertical, SurTokens.Spacing.md)
            }
            .background(Color.surSurfaceBackground)
            .navigationTitle("Sleep Timer")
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

    private var activeTimerCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "moon.zzz.fill")
                    .font(.title2)
                    .foregroundStyle(Color.surAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.stopAfterCurrentTrack ? "Stopping After Track" : "Sleep Timer Active")
                        .font(.subheadline.weight(.semibold))
                    if let formatted = player.sleepTimerFormattedRemaining {
                        Text(formatted)
                            .font(.title3.weight(.bold).monospacedDigit())
                            .foregroundStyle(Color.surAccent)
                    }
                }
                Spacer()
            }

            HStack(spacing: 10) {
                if !player.stopAfterCurrentTrack {
                    Button {
                        Haptics.light()
                        player.addSleepTimerMinutes(5)
                    } label: {
                        Label("+5 min", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.surAccent.opacity(0.16), in: RoundedRectangle(cornerRadius: SurTokens.Radius.md, style: .continuous))
                            .foregroundStyle(Color.surAccent)
                    }
                    .buttonStyle(SurPressScaleButtonStyle())
                }

                Button {
                    Haptics.light()
                    player.setSleepTimer(minutes: nil)
                } label: {
                    Label("Turn Off", systemImage: "xmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.red.opacity(0.16), in: RoundedRectangle(cornerRadius: SurTokens.Radius.md, style: .continuous))
                        .foregroundStyle(.red)
                }
                .buttonStyle(SurPressScaleButtonStyle())
            }
        }
        .padding(16)
        .background(Color.surAccent.opacity(colorScheme == .dark ? 0.12 : 0.08), in: RoundedRectangle(cornerRadius: SurTokens.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: SurTokens.Radius.card, style: .continuous)
                .strokeBorder(Color.surAccent.opacity(0.35), lineWidth: 1)
        )
    }
}

/// Isolated countdown pill so `sleepTimerRemaining` updates every second without re-rendering `NowPlayingSheet`.
struct NowPlayingSleepTimerPill: View {
    let player: AudioPlayerEngine
    let onTap: () -> Void

    var body: some View {
        if let summary = player.sleepTimerFormattedRemaining {
            Button(action: onTap) {
                HStack(spacing: 6) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.caption.weight(.semibold))
                    Text(summary)
                        .font(.caption.weight(.semibold).monospacedDigit())
                }
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(.ultraThinMaterial.opacity(0.65), in: Capsule())
                .overlay(
                    Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.7)
                )
            }
            .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.94))
        }
    }
}
