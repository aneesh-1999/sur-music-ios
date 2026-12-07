import SwiftUI

struct OnboardingView: View {
    @Binding var isPresented: Bool
    @State private var preferences = AppPreferences.shared
    @State private var nameInput: String = ""

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.surAccent.opacity(0.28), Color.black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()

                SurMusicLoaderView(title: "", compact: false)

                VStack(spacing: 8) {
                    Text("Welcome to Sur Music")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(.white)
                    Text("What should we call you?")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.72))
                }

                TextField("Your name", text: $nameInput)
                    .textFieldStyle(.plain)
                    .padding(16)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 28)

                Button {
                    Haptics.medium()
                    preferences.userDisplayName = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    preferences.hasCompletedOnboarding = true
                    isPresented = false
                } label: {
                    Text("Continue")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.surAccent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 28)

                Spacer()
            }
        }
    }
}
