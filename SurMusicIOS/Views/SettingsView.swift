import SwiftUI
import UniformTypeIdentifiers
import PhotosUI

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .data] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var library: MusicLibraryStore
    @Bindable var player: AudioPlayerEngine
    var isSheet: Bool = false
    @State private var preferences = AppPreferences.shared
    @State private var palette: ArtworkPalette = .fallback

    @State private var showEqualizer = false
    @State private var showSleepTimer = false
    @State private var showBackupExporter = false
    @State private var diagnosticsCopied = false
    @State private var showYouTubeSignIn = false
    @State private var ytAuth = YouTubeAuthService.shared
    @State private var showBackupImporter = false
    @State private var backupDoc: BackupDocument?
    @State private var statusBanner: String?
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isEditingName = false
    @State private var currentAppIconName: String? = UIApplication.shared.alternateIconName
    @State private var searchText: String = ""
    @FocusState private var nameFieldFocused: Bool

    private func matchesSearch(_ sectionTitle: String, keywords: String = "") -> Bool {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return true }
        return sectionTitle.localizedCaseInsensitiveContains(q) || keywords.localizedCaseInsensitiveContains(q)
    }

    private struct AppIconOption: Identifiable {
        let id: String
        let title: String
        let iconName: String? // nil = default AppIcon
        let previewAsset: String
    }

    private let appIconOptions: [AppIconOption] = [
        AppIconOption(id: "default", title: "Default", iconName: nil, previewAsset: "IconPreviewDefault"),
        AppIconOption(id: "black", title: "Obsidian", iconName: "AppIconBlack", previewAsset: "IconPreviewBlack"),
        AppIconOption(id: "white", title: "Pure White", iconName: "AppIconWhite", previewAsset: "IconPreviewWhite"),
        AppIconOption(id: "violet", title: "Violet", iconName: "AppIconViolet", previewAsset: "IconPreviewViolet"),
        AppIconOption(id: "teal", title: "Aurora", iconName: "AppIconTeal", previewAsset: "IconPreviewTeal"),
        AppIconOption(id: "gold", title: "Gold", iconName: "AppIconGold", previewAsset: "IconPreviewGold")
    ]

    var body: some View {
        ZStack(alignment: .top) {
            SurAmbientPaletteBackground(palette: palette)

            ScrollView(showsIndicators: false) {
                VStack(spacing: SurTokens.Spacing.lg) {
                    // Top floating bar (when presented as sheet)
                    if isSheet {
                        HStack {
                            Text("Account & Settings")
                                .font(.title2.weight(.bold))
                            Spacer()
                            SurRoundIconButton(
                                systemName: "xmark",
                                size: 34,
                                iconSize: 14,
                                accessibilityLabel: "Close Settings"
                            ) {
                                dismiss()
                            }
                        }
                        .padding(.top, 8)
                    }

                    // Search Settings Pill
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextField("Search settings...", text: $searchText)
                            .font(.subheadline)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.primary.opacity(0.06), in: Capsule())

                    if let statusBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                            Text(statusBanner)
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.surAccent, in: Capsule())
                        .shadow(color: Color.surAccent.opacity(0.35), radius: 10, y: 4)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        profileHeroSection
                    }

                    // 2. Appearance Section (Visual Surface Cards + Accent Palette)
                    if matchesSearch("Appearance", keywords: "theme accent color icon dark light") {
                        settingsSection(title: "Appearance") {
                        VStack(alignment: .leading, spacing: 14) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(AppSurfaceStyle.allCases) { style in
                                        let active = preferences.surfaceStyle == style
                                        Button {
                                            Haptics.selection()
                                            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                                preferences.surfaceStyle = style
                                            }
                                        } label: {
                                            VStack(spacing: 6) {
                                                ZStack(alignment: .bottomTrailing) {
                                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                        .fill(style.previewColor)
                                                        .frame(width: 62, height: 44)
                                                        .overlay(
                                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                                .strokeBorder(active ? Color.surAccent : Color.primary.opacity(0.14), lineWidth: active ? 2 : 0.8)
                                                        )

                                                    if active {
                                                        Image(systemName: "checkmark.circle.fill")
                                                            .font(.system(size: 13, weight: .bold))
                                                            .foregroundStyle(Color.surAccent)
                                                            .background(Circle().fill(.white).padding(2))
                                                            .padding(4)
                                                    }
                                                }

                                                Text(style.displayName)
                                                    .font(.caption2.weight(active ? .bold : .medium))
                                                    .foregroundStyle(active ? Color.surAccent : .secondary)
                                            }
                                        }
                                        .buttonStyle(SurPressScaleButtonStyle())
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.top, 14)
                            }

                            Divider().padding(.horizontal, 16)

                            HStack {
                                Text("Accent Color")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                HStack(spacing: 10) {
                                    ForEach(AccentTheme.allCases) { theme in
                                        let selected = preferences.accentTheme == theme
                                        Button {
                                            Haptics.selection()
                                            withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
                                                preferences.accentTheme = theme
                                            }
                                        } label: {
                                            ZStack {
                                                Circle()
                                                    .fill(theme.color)
                                                    .frame(width: 28, height: 28)
                                                    .shadow(color: selected ? theme.color.opacity(0.5) : .clear, radius: 6, y: 2)
                                                if selected {
                                                    Circle()
                                                        .strokeBorder(.white, lineWidth: 2.2)
                                                        .frame(width: 28, height: 28)
                                                }
                                            }
                                        }
                                        .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.85))
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 4)

                            Divider().padding(.horizontal, 16)

                            Toggle(isOn: $preferences.artworkThemingEnabled) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Artwork-Based Theming")
                                        .font(.subheadline.weight(.medium))
                                    Text("Tint backgrounds from the active track's artwork")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tint(Color.surAccent)
                            .padding(.horizontal, 16)

                            Divider().padding(.horizontal, 16)

                            Toggle(isOn: $preferences.hapticsEnabled) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Haptic Feedback")
                                        .font(.subheadline.weight(.medium))
                                    Text("Tactile feedback on taps, scrubbing, and controls")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tint(Color.surAccent)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 4)

                            Divider().padding(.horizontal, 16)

                            VStack(alignment: .leading, spacing: 10) {
                                Text("App Icon")
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 16)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(appIconOptions) { option in
                                            let isSelected = currentAppIconName == option.iconName
                                            Button {
                                                Haptics.selection()
                                                applyAppIcon(option)
                                            } label: {
                                                VStack(spacing: 6) {
                                                    Image(option.previewAsset)
                                                        .resizable()
                                                        .scaledToFill()
                                                        .frame(width: 58, height: 58)
                                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                                        .overlay(
                                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                                .strokeBorder(isSelected ? Color.surAccent : Color.primary.opacity(0.14), lineWidth: isSelected ? 2.5 : 0.8)
                                                        )
                                                        .shadow(color: isSelected ? Color.surAccent.opacity(0.35) : .black.opacity(0.15), radius: 6, y: 3)

                                                    Text(option.title)
                                                        .font(.caption2.weight(isSelected ? .bold : .medium))
                                                        .foregroundStyle(isSelected ? Color.surAccent : .secondary)
                                                }
                                            }
                                            .buttonStyle(SurPressScaleButtonStyle())
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }
                            .padding(.bottom, 14)
                        }
                    }

                    }

                    // 3. Audio & Equalizer Section
                    if matchesSearch("Audio & Playback", keywords: "crossfade audio equalizer eq sleep timer diagnostics logs copy") {
                        settingsSection(title: "Audio & Playback") {
                        VStack(spacing: 0) {
                            Button {
                                Haptics.light()
                                showEqualizer = true
                            } label: {
                                settingsIconRow(
                                    icon: "slider.vertical.3",
                                    tint: .indigo,
                                    title: "15-Band Equalizer",
                                    trailingText: EqualizerEngine.shared.isEnabled ? "On" : "Off",
                                    showChevron: true
                                )
                            }
                            .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.98))

                            Divider().padding(.leading, 56)

                            Button {
                                Haptics.light()
                                showSleepTimer = true
                            } label: {
                                settingsIconRow(
                                    icon: player.isSleepTimerActive ? "moon.zzz.fill" : "moon.zzz",
                                    tint: .teal,
                                    title: "Sleep Timer",
                                    trailingText: player.sleepTimerFormattedRemaining ?? "Off",
                                    showChevron: true
                                )
                            }
                            .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.98))

                            Divider().padding(.leading, 56)

                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 12) {
                                    settingsIconBadge("waveform.path", tint: .purple)
                                    Text("Crossfade")
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text(preferences.crossfadeSeconds == 0 ? "Off" : "\(Int(preferences.crossfadeSeconds))s")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }

                                Picker("Crossfade", selection: $preferences.crossfadeSeconds) {
                                    Text("Off").tag(0.0)
                                    Text("2s").tag(2.0)
                                    Text("3s").tag(3.0)
                                    Text("5s").tag(5.0)
                                    Text("8s").tag(8.0)
                                }
                                .pickerStyle(.segmented)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)

                            Divider().opacity(0.4)

                            Toggle(isOn: $preferences.automixEnabled) {
                                HStack(spacing: 12) {
                                    settingsIconBadge("infinity", tint: .pink)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Smart Automix")
                                            .font(.subheadline.weight(.medium))
                                        Text("S-curve dual-player DJ transitions")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .tint(Color.surAccent)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)

                            Divider().padding(.leading, 56)

                            Toggle(isOn: $preferences.normalizeVolume) {
                                HStack(spacing: 12) {
                                    settingsIconBadge("speaker.wave.2.circle.fill", tint: .teal)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Loudness Normalization")
                                            .font(.subheadline.weight(.medium))
                                        Text("Uses YouTube loudness metadata when available")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .tint(Color.surAccent)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)

                            Divider().padding(.leading, 56)

                            Toggle(isOn: $preferences.skipSilenceEnabled) {
                                HStack(spacing: 12) {
                                    settingsIconBadge("forward.end.alt.fill", tint: .orange)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Skip Silence")
                                            .font(.subheadline.weight(.medium))
                                        Text("Skip silent track intros and trailing silence")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .tint(Color.surAccent)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)

                            Divider().padding(.leading, 56)

                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 12) {
                                    settingsIconBadge("tuningfork", tint: .mint)
                                    Text("Tempo & Pitch")
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text("\(String(format: "%.2g×", player.playbackRate)) · \(player.pitchSemitones == 0 ? "0 st" : String(format: "%+.0f st", player.pitchSemitones))")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                Picker("Tempo", selection: $player.playbackRate) {
                                    Text("0.75×").tag(Float(0.75))
                                    Text("1×").tag(Float(1.0))
                                    Text("1.25×").tag(Float(1.25))
                                    Text("1.5×").tag(Float(1.5))
                                }
                                .pickerStyle(.segmented)
                                Slider(value: $player.pitchSemitones, in: -6...6, step: 1)
                                    .tint(Color.surAccent)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)

                            Divider().padding(.leading, 56)

                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 12) {
                                    settingsIconBadge("person.badge.key.fill", tint: ytAuth.isSignedIn ? .green : .red)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("YouTube Music (Optional)")
                                            .font(.subheadline.weight(.medium))
                                        Text(ytAuth.isSignedIn
                                             ? "Signed in · Stored in Apple Keychain"
                                             : "For age-restricted & Premium audio")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if ytAuth.isSignedIn {
                                        Button(ytAuth.isSyncing ? "Syncing..." : "Sync") {
                                            Haptics.light()
                                            Task { await ytAuth.syncYouTubeMusic(into: library) }
                                        }
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color.surAccent, in: Capsule())
                                        .disabled(ytAuth.isSyncing)

                                        Button("Sign Out") {
                                            Haptics.selection()
                                            ytAuth.signOut()
                                        }
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.red)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color.red.opacity(0.12), in: Capsule())
                                    } else {
                                        Button("Sign In") {
                                            Haptics.light()
                                            showYouTubeSignIn = true
                                        }
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Color.surAccent, in: Capsule())
                                    }
                                }
                                Text("Your session cookie is stored only in Apple Keychain (never UserDefaults) and sent solely to youtube.com / music.youtube.com.")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .sheet(isPresented: $showYouTubeSignIn) {
                                YouTubeMusicSignInSheet()
                            }

                            Divider().padding(.leading, 56)

                            Button {
                                Haptics.light()
                                let report = PlaybackDiagnosticsStore.shared.formattedReport(platform: "iOS")
                                UIPasteboard.general.string = report
                                diagnosticsCopied = true
                                Task { @MainActor in
                                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                                    diagnosticsCopied = false
                                }
                            } label: {
                                let count = PlaybackDiagnosticsStore.shared.recentReports.count
                                settingsIconRow(
                                    icon: diagnosticsCopied ? "checkmark.circle.fill" : "doc.on.doc",
                                    tint: diagnosticsCopied ? .green : .blue,
                                    title: diagnosticsCopied ? "Diagnostics Copied" : "Copy Playback Diagnostics",
                                    trailingText: count > 0 ? "\(count) tracks" : "Ready",
                                    showChevron: false
                                )
                            }
                            .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.98))
                        }
                    }

                    }

                    // 4. Lyrics & Video Section
                    if matchesSearch("Lyrics & Video", keywords: "karaoke scroll canvas wavy seek quality") {
                        settingsSection(title: "Lyrics & Video") {
                        VStack(spacing: 0) {
                            settingsToggleRow(
                                icon: "sparkles.tv",
                                tint: .pink,
                                title: "Word-by-Word Karaoke",
                                isOn: $preferences.lyricsWordByWord
                            )
                            Divider().padding(.leading, 56)
                            settingsToggleRow(
                                icon: "arrow.up.arrow.down",
                                tint: .blue,
                                title: "Auto-Scroll Lyrics",
                                isOn: $preferences.lyricsAutoScroll
                            )
                            Divider().padding(.leading, 56)
                            settingsToggleRow(
                                icon: "rectangle.stack.badge.play",
                                tint: .indigo,
                                title: "Animated Motion Canvas",
                                isOn: $preferences.animatedCanvasEnabled
                            )
                            Divider().padding(.leading, 56)
                            settingsToggleRow(
                                icon: "waveform.path",
                                tint: .purple,
                                title: "Wavy Seek Bar",
                                isOn: $preferences.wavySeekBarEnabled
                            )
                            Divider().padding(.leading, 56)

                            HStack(spacing: 12) {
                                settingsIconBadge("textformat.size", tint: .teal)
                                Text("Lyrics Size")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Picker("Lyrics Size", selection: $preferences.lyricsFontSize) {
                                    ForEach(LyricsFontScale.allCases, id: \.self) { scale in
                                        Text(scale.rawValue).tag(scale)
                                    }
                                }
                                .pickerStyle(.menu)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)

                            Divider().padding(.leading, 56)

                            HStack(spacing: 12) {
                                settingsIconBadge("play.tv", tint: .orange)
                                Text("Video Quality")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Picker("Video Quality", selection: $preferences.preferredVideoQuality) {
                                    ForEach(VideoQualityPreference.allCases, id: \.self) { q in
                                        Text(q.rawValue).tag(q)
                                    }
                                }
                                .pickerStyle(.menu)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                        }
                    }

                    }

                    // 5. Storage & Backup Section
                    if matchesSearch("Storage & Backup", keywords: "downloads cache backup export import clear") {
                        settingsSection(title: "Storage & Backup") {
                        let summary = library.downloadedStorageSummary()
                        VStack(spacing: 0) {
                            HStack(spacing: 12) {
                                settingsIconBadge("internaldrive.fill", tint: .green)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Offline Downloads")
                                        .font(.subheadline.weight(.medium))
                                    Text("\(summary.count) songs · \(summary.formattedSize)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if summary.count > 0 {
                                    Button("Clear") {
                                        Haptics.selection()
                                        library.clearAllDownloads()
                                        showBanner("Cleared offline downloads.")
                                    }
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.red)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.red.opacity(0.12), in: Capsule())
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)

                            Divider().padding(.leading, 56)

                            Button {
                                Haptics.selection()
                                URLCache.shared.removeAllCachedResponses()
                                if let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
                                    let bioCache = dir.appendingPathComponent("artist_about_cache_v1.json")
                                    try? FileManager.default.removeItem(at: bioCache)
                                }
                                showBanner("Cleared artwork & bio caches.")
                            } label: {
                                settingsIconRow(
                                    icon: "sparkles",
                                    tint: .indigo,
                                    title: "Clear Artwork & Bio Cache",
                                    trailingText: nil,
                                    showChevron: false
                                )
                            }
                            .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.98))

                            Divider().padding(.leading, 56)

                            Button {
                                Haptics.selection()
                                library.clearRecentSearches()
                                showBanner("Cleared recent searches.")
                            } label: {
                                settingsIconRow(
                                    icon: "magnifyingglass",
                                    tint: .cyan,
                                    title: "Clear Search History",
                                    trailingText: "\(library.recentSearches.count)",
                                    showChevron: false
                                )
                            }
                            .buttonStyle(SurPressScaleButtonStyle(pressedScale: 0.98))

                            Divider().padding(.leading, 56)

                            HStack(spacing: 10) {
                                Button {
                                    Haptics.light()
                                    do {
                                        let data = try library.exportBackupData(preferences: preferences)
                                        backupDoc = BackupDocument(data: data)
                                        showBackupExporter = true
                                    } catch {
                                        showBanner("Could not export backup.")
                                    }
                                } label: {
                                    Label("Export Backup", systemImage: "square.and.arrow.up")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(Color.surAccent, in: Capsule())
                                        .foregroundStyle(.white)
                                }
                                .buttonStyle(SurPressScaleButtonStyle())

                                Button {
                                    Haptics.light()
                                    showBackupImporter = true
                                } label: {
                                    Label("Restore Backup", systemImage: "square.and.arrow.down")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .liquidGlassCapsule(interactive: true)
                                        .foregroundStyle(Color.surAccent)
                                }
                                .buttonStyle(SurPressScaleButtonStyle())
                            }
                            .padding(14)
                        }
                    }

                    }

                    // 6. About Sur Music & Creator (Developer Code Card)
                    if matchesSearch("About & Creator", keywords: "github website version") {
                        settingsSection(title: "About & Creator") {
                        VStack(spacing: 0) {
                            // Code-style Creator Header
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(spacing: 14) {
                                    ArtworkView(
                                        artworkURL: URL(string: "https://github.com/Anishddc.png"),
                                        cornerRadius: 26,
                                        symbolName: "person.fill"
                                    )
                                    .frame(width: 54, height: 54)
                                    .clipShape(Circle())
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.surAccent.opacity(0.6), lineWidth: 1.5)
                                    )

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("Aneesh Dallakoti")
                                            .font(.subheadline.weight(.bold))
                                        Text("@Anishddc · Creator & Developer")
                                            .font(.system(.caption, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }

                                // Monospaced Code Spec Block
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text("let")
                                            .foregroundStyle(.pink)
                                        Text("app")
                                            .foregroundStyle(.primary)
                                        Text("=")
                                            .foregroundStyle(.secondary)
                                        Text("\"Sur Music for iOS\"")
                                            .foregroundStyle(.mint)
                                    }
                                    HStack(spacing: 6) {
                                        Text("let")
                                            .foregroundStyle(.pink)
                                        Text("version")
                                            .foregroundStyle(.primary)
                                        Text("=")
                                            .foregroundStyle(.secondary)
                                        Text("\"v1.2.0 (Liquid Glass)\"")
                                            .foregroundStyle(.orange)
                                    }
                                    HStack(spacing: 6) {
                                        Text("let")
                                            .foregroundStyle(.pink)
                                        Text("stack")
                                            .foregroundStyle(.primary)
                                        Text("=")
                                            .foregroundStyle(.secondary)
                                        Text("[\"SwiftUI\", \"AVFoundation\"]")
                                            .foregroundStyle(.cyan)
                                    }
                                }
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.8)
                                )
                            }
                            .padding(16)

                            Divider().padding(.leading, 56)
                            aboutLinkRow(
                                title: "Sur Music for macOS",
                                subtitle: "github.com/aneesh-1999/sur-music (v1.2.0)",
                                icon: "laptopcomputer",
                                tint: .purple,
                                url: "https://github.com/aneesh-1999/sur-music"
                            )
                            Divider().padding(.leading, 56)
                            aboutLinkRow(
                                title: "Official Website",
                                subtitle: "aneesh-1999.github.io/sur-music",
                                icon: "globe",
                                tint: .teal,
                                url: "https://aneesh-1999.github.io/sur-music/"
                            )
                            Divider().padding(.leading, 56)
                            aboutLinkRow(
                                title: "Creator GitHub",
                                subtitle: "github.com/Anishddc",
                                icon: "chevron.left.forwardslash.chevron.right",
                                tint: .indigo,
                                url: "https://github.com/Anishddc"
                            )
                            Divider().padding(.leading, 56)
                            aboutLinkRow(
                                title: "Portfolio",
                                subtitle: "anishdallakoti.com.np",
                                icon: "safari",
                                tint: .blue,
                                url: "https://anishdallakoti.com.np"
                            )
                            Divider().padding(.leading, 56)
                            aboutLinkRow(
                                title: "Instagram",
                                subtitle: "@iam_aneesh.d",
                                icon: "camera",
                                tint: .pink,
                                url: "https://instagram.com/iam_aneesh.d"
                            )
                        }
                    }

                    }

                    // 7. Special Thanks & Credits
                    if matchesSearch("Credits & Gratitude", keywords: "sponsorblock wikipedia") {
                        settingsSection(title: "Credits & Gratitude") {
                        VStack(spacing: 0) {
                            HStack(spacing: 10) {
                                Image(systemName: "heart.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(.pink)
                                Text("Sur Music would not be possible without these open-source projects and lyric providers.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)

                            Divider().padding(.leading, 56)
                            aboutLinkRow(
                                title: "LastWave (LastWave-native)",
                                subtitle: "UI/UX inspiration & streaming architecture",
                                icon: "waveform.circle.fill",
                                tint: .indigo,
                                url: "https://github.com/Clash-Projects/LastWave-native"
                            )
                            Divider().padding(.leading, 56)
                            aboutLinkRow(
                                title: "LRCLIB",
                                subtitle: "Time-synced & plain lyrics provider (lrclib.net)",
                                icon: "quote.bubble.fill",
                                tint: .mint,
                                url: "https://lrclib.net"
                            )
                            Divider().padding(.leading, 56)
                            aboutLinkRow(
                                title: "SponsorBlock",
                                subtitle: "Music video intro & segment skipping",
                                icon: "forward.end.fill",
                                tint: .orange,
                                url: "https://sponsor.ajay.app"
                            )
                        }
                    }
                    }
                }
                .padding(.horizontal, SurTokens.Spacing.page)
                .padding(.bottom, player.currentTrack != nil ? 120 : 32)
            }
            .trackChromeScroll(coordinateSpaceName: "settingsScroll")
        }
        .background(SurTokens.Colors.surfaceBase)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: player.currentTrack?.id) {
            if let track = player.currentTrack {
                palette = await ArtworkPaletteExtractor.shared.palette(for: track)
            }
        }
        .sheet(isPresented: $showEqualizer) {
            EqualizerSheet()
        }
        .sheet(isPresented: $showSleepTimer) {
            SleepTimerSheet(player: player)
        }
        .fileExporter(
            isPresented: $showBackupExporter,
            document: backupDoc,
            contentType: .json,
            defaultFilename: "SurMusicBackup.surmusicbackup"
        ) { result in
            if case .success = result {
                showBanner("Backup exported successfully.")
            }
        }
        .fileImporter(
            isPresented: $showBackupImporter,
            allowedContentTypes: [.json, .data]
        ) { result in
            if case .success(let url) = result {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url),
                   let summary = try? library.restoreBackupData(data, preferences: preferences) {
                    showBanner("Restored \(summary.trackCount) tracks & \(summary.playlistCount) playlists.")
                } else {
                    showBanner("Could not restore backup file.")
                }
            }
        }
    }

    // MARK: - Profile Hero

    private var profileHeroSection: some View {
        VStack(spacing: 14) {
            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                ZStack(alignment: .bottomTrailing) {
                    UserAvatarCircleView(avatarData: preferences.userAvatarData, size: 88)
                        .shadow(color: Color.surAccent.opacity(0.32), radius: 16, y: 6)

                    Image(systemName: "camera.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(7)
                        .background(Color.surAccent, in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 1))
                }
            }
            .buttonStyle(SurPressScaleButtonStyle())
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let raw = try? await newItem.loadTransferable(type: Data.self),
                       let uiImage = UIImage(data: raw),
                       let jpeg = uiImage.jpegData(compressionQuality: 0.78) {
                        preferences.userAvatarData = jpeg
                    }
                }
            }

            VStack(spacing: 4) {
                if isEditingName {
                    TextField("Your Name", text: $preferences.userDisplayName)
                        .font(.title3.weight(.bold))
                        .multilineTextAlignment(.center)
                        .focused($nameFieldFocused)
                        .onSubmit { isEditingName = false }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .liquidGlassCapsule()
                        .frame(maxWidth: 240)
                } else {
                    Button {
                        Haptics.light()
                        isEditingName = true
                        nameFieldFocused = true
                    } label: {
                        HStack(spacing: 6) {
                            let name = preferences.userDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
                            Text(name.isEmpty ? "Tap to Set Name" : name)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.primary)
                            Image(systemName: "pencil")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.surAccent)
                        }
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: SurTokens.Spacing.md) {
                    VStack(spacing: 2) {
                        Text("\(library.tracks.count)")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                        Text("Songs")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Divider().frame(height: 22)
                    VStack(spacing: 2) {
                        Text("\(library.playlists.count)")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                        Text("Playlists")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Divider().frame(height: 22)
                    VStack(spacing: 2) {
                        Text("\(library.favoriteTracks.count)")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                        Text("Favourites")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 4)

                if preferences.userAvatarData != nil {
                    Button("Reset to Sur Icon") {
                        Haptics.selection()
                        preferences.userAvatarData = nil
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(SurTokens.Colors.accent)
                    .padding(.top, 2)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .padding(.horizontal, SurTokens.Spacing.md)
        .background {
            RoundedRectangle(cornerRadius: SurTokens.Radius.hero, style: .continuous)
                .fill(SurTokens.Colors.surfaceElevated(colorScheme))
                .overlay(
                    RoundedRectangle(cornerRadius: SurTokens.Radius.hero, style: .continuous)
                        .fill(palette.primary.opacity(colorScheme == .dark ? 0.12 : 0.07))
                )
        }
        .overlay(
            RoundedRectangle(cornerRadius: SurTokens.Radius.hero, style: .continuous)
                .strokeBorder(SurTokens.Colors.stroke(colorScheme), lineWidth: 0.75)
        )
    }

    // MARK: - Section & Row Builders

    private func settingsSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SurTokens.Spacing.xs) {
            Text(title.uppercased())
                .font(SurTokens.TypeScale.badge)
                .tracking(0.6)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)

            SurSurfaceCard(cornerRadius: SurTokens.Radius.card) {
                content()
            }
        }
    }

    private func settingsIconBadge(_ systemName: String, tint: Color) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func settingsIconRow(
        icon: String,
        tint: Color,
        title: String,
        trailingText: String? = nil,
        showChevron: Bool
    ) -> some View {
        HStack(spacing: 12) {
            settingsIconBadge(icon, tint: tint)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
            Spacer()
            if let trailingText {
                Text(trailingText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            if showChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func settingsToggleRow(icon: String, tint: Color, title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            settingsIconBadge(icon, tint: tint)
            Toggle(title, isOn: isOn)
                .font(.subheadline.weight(.medium))
                .tint(Color.surAccent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func aboutLinkRow(title: String, subtitle: String, icon: String, tint: Color, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 12) {
                settingsIconBadge(icon, tint: tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
        }
    }

    private func applyAppIcon(_ option: AppIconOption) {
        guard UIApplication.shared.supportsAlternateIcons else {
            showBanner("Alternate icons are not supported on this device.")
            return
        }
        UIApplication.shared.setAlternateIconName(option.iconName) { error in
            Task { @MainActor in
                if let error {
                    showBanner("Icon change failed: \(error.localizedDescription)")
                } else {
                    currentAppIconName = option.iconName
                    showBanner("App icon changed to \(option.title).")
                }
            }
        }
    }

    private func showBanner(_ message: String) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            statusBanner = message
        }
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            withAnimation(.easeOut(duration: 0.25)) {
                statusBanner = nil
            }
        }
    }
}
