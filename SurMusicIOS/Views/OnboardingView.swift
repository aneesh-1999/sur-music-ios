import SwiftUI

struct OnboardingView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var isPresented: Bool
    @State private var preferences = AppPreferences.shared
    @State private var nameInput: String = ""

    var body: some View {
        ZStack {
            SurAmbientPaletteBackground(palette: .fallback)

            VStack(spacing: SurTokens.Spacing.lg) {
                Spacer()

                SurMusicLoaderView(title: "", compact: false)

                VStack(spacing: SurTokens.Spacing.xs) {
                    Text("Welcome to Sur Music")
                        .font(SurTokens.TypeScale.pageTitle)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                    Text("What should we call you?")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                TextField("Your name", text: $nameInput)
                    .textFieldStyle(.plain)
                    .padding(SurTokens.Spacing.md)
                    .background(SurTokens.Colors.surfaceElevated(colorScheme), in: RoundedRectangle(cornerRadius: SurTokens.Radius.lg, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: SurTokens.Radius.lg, style: .continuous)
                            .strokeBorder(SurTokens.Colors.stroke(colorScheme), lineWidth: 0.75)
                    )
                    .foregroundStyle(.primary)
                    .padding(.horizontal, SurTokens.Spacing.xl)

                Button {
                    Haptics.medium()
                    preferences.userDisplayName = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    preferences.hasCompletedOnboarding = true
                    isPresented = false
                } label: {
                    Text("Continue")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, SurTokens.Spacing.md)
                        .background(SurTokens.Colors.accent, in: RoundedRectangle(cornerRadius: SurTokens.Radius.lg, style: .continuous))
                        .foregroundStyle(.white)
                }
                .buttonStyle(SurPressScaleButtonStyle())
                .padding(.horizontal, SurTokens.Spacing.xl)

                Spacer()
            }
            .padding(.horizontal, SurTokens.Spacing.page)
        }
    }
}
