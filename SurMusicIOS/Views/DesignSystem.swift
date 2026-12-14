import SwiftUI

// MARK: - Design Tokens

enum SurTokens {
    enum Spacing {
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let page: CGFloat = 20
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
    }

    enum Radius {
        static let sm: CGFloat = 10
        static let md: CGFloat = 14
        static let lg: CGFloat = 18
        static let card: CGFloat = 20
        static let hero: CGFloat = 24
    }

    enum Motion {
        static let transition = Animation.spring(response: 0.45, dampingFraction: 0.86)
        static let press = Animation.spring(response: 0.24, dampingFraction: 0.78)
    }

    enum Colors {
        @MainActor static var accent: Color { Color.surAccent }
        @MainActor static var surfaceBase: Color { Color.surSurfaceBackground }

        @MainActor static func surfaceElevated(_ scheme: ColorScheme) -> Color {
            if scheme == .dark && AppPreferences.shared.surfaceStyle == .plainBlack {
                return Color.white.opacity(0.055)
            }
            return scheme == .dark ? Color.white.opacity(0.075) : Color.black.opacity(0.045)
        }

        @MainActor static func surfaceSubtle(_ scheme: ColorScheme) -> Color {
            if scheme == .dark && AppPreferences.shared.surfaceStyle == .plainBlack {
                return Color.white.opacity(0.035)
            }
            return scheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.03)
        }

        static func stroke(_ scheme: ColorScheme) -> Color {
            scheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.08)
        }
    }

    enum TypeScale {
        static let pageTitle = Font.largeTitle.weight(.bold)
        static let sectionTitle = Font.title2.weight(.bold)
        static let cardTitle = Font.headline.weight(.bold)
        static let rowTitle = Font.subheadline.weight(.semibold)
        static let rowSubtitle = Font.caption
        static let badge = Font.caption2.weight(.bold)
    }
}

// MARK: - Ambient Artwork Palette Backdrop

struct SurAmbientPaletteBackground: View {
    let palette: ArtworkPalette
    @Environment(\.colorScheme) private var colorScheme
    @State private var preferences = AppPreferences.shared

    var body: some View {
        let isPureBlack = preferences.surfaceStyle == .plainBlack
        let primaryOpacity: Double = isPureBlack ? 0.08 : (colorScheme == .dark ? 0.22 : 0.12)
        let secondaryOpacity: Double = isPureBlack ? 0.03 : (colorScheme == .dark ? 0.09 : 0.04)
        let tertiaryOpacity: Double = isPureBlack ? 0.04 : (colorScheme == .dark ? 0.10 : 0.05)

        ZStack {
            SurTokens.Colors.surfaceBase

            if preferences.artworkThemingEnabled {
                RadialGradient(
                    colors: [
                        palette.primary.opacity(primaryOpacity),
                        palette.secondary.opacity(secondaryOpacity),
                        .clear
                    ],
                    center: .topLeading,
                    startRadius: 20,
                    endRadius: 480
                )

                RadialGradient(
                    colors: [
                        palette.tertiary.opacity(tertiaryOpacity),
                        .clear
                    ],
                    center: .topTrailing,
                    startRadius: 10,
                    endRadius: 360
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - Section Header

struct SurSectionHeader<Destination: View>: View {
    let title: String
    var subtitle: String? = nil
    var accent: Color? = nil
    var seeAllTitle: String = "See All"
    var destination: (() -> Destination)? = nil
    var onSeeAll: (() -> Void)? = nil

    @MainActor
    private var resolvedAccent: Color {
        accent ?? SurTokens.Colors.accent
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: SurTokens.Spacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(SurTokens.TypeScale.sectionTitle)
                    .foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(SurTokens.TypeScale.rowSubtitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            if let destination {
                NavigationLink(destination: destination) {
                    Text(seeAllTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(resolvedAccent)
                }
            } else if let onSeeAll {
                Button(seeAllTitle, action: onSeeAll)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(resolvedAccent)
            }
        }
    }
}

extension SurSectionHeader where Destination == EmptyView {
    init(
        title: String,
        subtitle: String? = nil,
        accent: Color? = nil,
        seeAllTitle: String = "See All",
        onSeeAll: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.accent = accent
        self.seeAllTitle = seeAllTitle
        self.destination = nil
        self.onSeeAll = onSeeAll
    }
}

// MARK: - Surface Card

struct SurSurfaceCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = SurTokens.Radius.card
    var tint: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(SurTokens.Colors.surfaceElevated(colorScheme))
                    .overlay {
                        if let tint {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(tint.opacity(colorScheme == .dark ? 0.10 : 0.06))
                        }
                    }
            }
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(SurTokens.Colors.stroke(colorScheme), lineWidth: 0.75)
            )
    }
}

// MARK: - Pill Chip

struct SurPillChip: View {
    let title: String
    var icon: String? = nil
    let isSelected: Bool
    var activeColor: Color? = nil
    var action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let fill = activeColor ?? SurTokens.Colors.accent
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.caption.weight(.semibold))
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, SurTokens.Spacing.md)
            .padding(.vertical, SurTokens.Spacing.xs)
            .background(
                isSelected ? fill : SurTokens.Colors.surfaceElevated(colorScheme),
                in: Capsule()
            )
            .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(SurPressScaleButtonStyle())
    }
}

// MARK: - Round Icon Button

struct SurRoundIconButton: View {
    let systemName: String
    var size: CGFloat = 38
    var iconSize: CGFloat = 16
    var tint: Color = .primary
    var background: Color? = nil
    var accessibilityLabel: String
    var action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button {
            Haptics.light()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(
                    background ?? SurTokens.Colors.surfaceElevated(colorScheme),
                    in: Circle()
                )
        }
        .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.90))
        .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: - Cover Card

struct SurCoverCard: View {
    let title: String
    var subtitle: String? = nil
    let artworkURL: URL?
    var artworkData: Data? = nil
    var size: CGFloat = 152
    var cornerRadius: CGFloat = SurTokens.Radius.md
    var symbolName: String = "music.note"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkView(
                artworkData: artworkData,
                artworkURL: artworkURL,
                cornerRadius: cornerRadius,
                symbolName: symbolName
            )
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.14), radius: 8, y: 4)

            Text(title)
                .font(SurTokens.TypeScale.rowTitle)
                .foregroundStyle(.primary)
                .lineLimit(1)

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(SurTokens.TypeScale.rowSubtitle)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .frame(width: size, alignment: .leading)
    }
}

// MARK: - Empty State

struct SurEmptyState: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: SurTokens.Spacing.sm) {
            Image(systemName: icon)
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(SurTokens.Colors.accent.opacity(0.85))
                .padding(.bottom, 2)

            Text(title)
                .font(SurTokens.TypeScale.cardTitle)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, SurTokens.Spacing.md)

            if let actionTitle, let action {
                Button {
                    Haptics.light()
                    action()
                } label: {
                    Text(actionTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                        .background(SurTokens.Colors.accent, in: Capsule())
                }
                .buttonStyle(SurPressScaleButtonStyle())
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, SurTokens.Spacing.xl)
        .padding(.horizontal, SurTokens.Spacing.page)
    }
}
