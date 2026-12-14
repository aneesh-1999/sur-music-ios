import SwiftUI
import UIKit
import AVKit
import AVFoundation

extension Color {
    @MainActor
    static var surAccent: Color {
        AppPreferences.shared.accentTheme.color
    }

    @MainActor
    static var surSurfaceBackground: Color {
        switch AppPreferences.shared.surfaceStyle {
        case .plainBlack:
            return .black
        case .midnightGlass:
            return Color(red: 0.05, green: 0.06, blue: 0.11)
        case .light:
            return Color(uiColor: .systemGroupedBackground)
        case .dark, .system:
            return Color(uiColor: .systemBackground)
        }
    }
}

enum Haptics {
    @MainActor
    static func light() {
        guard AppPreferences.shared.hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @MainActor
    static func medium() {
        guard AppPreferences.shared.hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    @MainActor
    static func selection() {
        guard AppPreferences.shared.hapticsEnabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

struct LiquidGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 20
    var interactive: Bool = false

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if interactive {
                content
                    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } else {
                content
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.28), .white.opacity(0.06)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.85
                        )
                )
        }
    }
}

extension View {
    func liquidGlass(cornerRadius: CGFloat = 20, interactive: Bool = false) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, interactive: interactive))
    }

    @ViewBuilder
    func liquidGlassCapsule(interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if interactive {
                self.glassEffect(.regular.interactive(), in: Capsule())
            } else {
                self.glassEffect(.regular, in: Capsule())
            }
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.42), .white.opacity(0.1)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.9
                        )
                )
        }
    }

    @ViewBuilder
    func liquidGlassCircle(interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if interactive {
                self.glassEffect(.regular.interactive(), in: Circle())
            } else {
                self.glassEffect(.regular, in: Circle())
            }
        } else {
            self
                .background(.ultraThinMaterial, in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.42), .white.opacity(0.1)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.85
                        )
                )
        }
    }
}

/// Cached UIImage loader for local artwork Data or remote artwork URLs.
actor RemoteArtworkCache {
    static let shared = RemoteArtworkCache()
    private var cache: [URL: UIImage] = [:]

    func image(for url: URL) async -> UIImage? {
        if let hit = cache[url] { return hit }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let img = UIImage(data: data) {
                cache[url] = img
                return img
            }
        } catch {
            return nil
        }
        return nil
    }
}

struct ArtworkView: View {
    let artworkData: Data?
    let artworkURL: URL?
    var cornerRadius: CGFloat = 12
    var symbolName: String = "music.note"

    @State private var remoteImage: UIImage?

    init(track: Track, cornerRadius: CGFloat = 12) {
        self.artworkData = track.artworkData
        self.artworkURL = track.artworkURL
        self.cornerRadius = cornerRadius
    }

    init(artworkData: Data? = nil, artworkURL: URL? = nil, cornerRadius: CGFloat = 12, symbolName: String = "music.note") {
        self.artworkData = artworkData
        self.artworkURL = artworkURL
        self.cornerRadius = cornerRadius
        self.symbolName = symbolName
    }

    var body: some View {
        Group {
            if let data = artworkData, let img = UIImage(data: data) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else if let remoteImage {
                Image(uiImage: remoteImage)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [Color.surAccent.opacity(0.32), Color.surAccent.opacity(0.1)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: symbolName)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: artworkURL) {
            guard artworkData == nil, let url = artworkURL else { return }
            remoteImage = await RemoteArtworkCache.shared.image(for: url)
        }
    }
}

/// Native iOS AirPlay & Bluetooth audio output route picker.
struct AirPlayRoutePicker: UIViewRepresentable {
    var tintColor: UIColor = .white
    var activeTintColor: UIColor = UIColor(Color.surAccent)

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = tintColor
        picker.activeTintColor = activeTintColor
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = tintColor
        uiView.activeTintColor = activeTintColor
    }
}

/// Tracks the active iOS audio output route (AirPods, Bluetooth earbuds, headphones, AirPlay, or speaker).
@MainActor
@Observable
final class AudioRouteMonitor {
    static let shared = AudioRouteMonitor()

    private(set) var iconName: String = "airplayaudio"
    private(set) var deviceName: String?
    private(set) var isExternalRoute: Bool = false

    @ObservationIgnored private var routeObserver: NSObjectProtocol?

    private init() {
        refreshRoute()
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshRoute()
            }
        }
    }

    func refreshRoute() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        guard let output = outputs.first else {
            iconName = "airplayaudio"
            deviceName = nil
            isExternalRoute = false
            return
        }

        let name = output.portName
        let lower = name.lowercased()

        switch output.portType {
        case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
            isExternalRoute = true
            deviceName = name
            if lower.contains("airpods max") {
                iconName = "airpodsmax"
            } else if lower.contains("airpods pro") {
                iconName = "airpodspro"
            } else {
                iconName = "airpods"
            }
        case .headphones, .usbAudio:
            isExternalRoute = true
            deviceName = name
            iconName = "headphones"
        case .airPlay:
            isExternalRoute = true
            deviceName = name
            if lower.contains("speaker") || lower.contains("homepod") || lower.contains("sonos") {
                iconName = "hifispeaker"
            } else {
                iconName = "airplayaudio"
            }
        case .lineOut:
            isExternalRoute = true
            deviceName = name
            iconName = "hifispeaker"
        default:
            isExternalRoute = false
            deviceName = nil
            iconName = "airplayaudio"
        }
    }
}

/// Full-bounds transparent AVRoutePickerView container so every pixel of a custom
/// SwiftUI route button triggers the native iOS AirPlay / Bluetooth route sheet.
private final class FullBoundsRoutePickerView: UIView {
    let picker = AVRoutePickerView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        picker.tintColor = .clear
        picker.activeTintColor = .clear
        picker.backgroundColor = .clear
        picker.prioritizesVideoDevices = false
        addSubview(picker)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        picker.frame = bounds
        for subview in picker.subviews {
            subview.frame = bounds
        }
    }
}

private struct HiddenAirPlayRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> FullBoundsRoutePickerView {
        FullBoundsRoutePickerView()
    }

    func updateUIView(_ uiView: FullBoundsRoutePickerView, context: Context) {
        uiView.picker.tintColor = .clear
        uiView.picker.activeTintColor = .clear
    }
}

/// Apple Music-style route picker button that shows connected AirPods/earbuds icon & name.
struct AudioRoutePickerButton: View {
    @State private var monitor = AudioRouteMonitor.shared

    var body: some View {
        Image(systemName: monitor.iconName)
            .font(.system(size: 19, weight: .semibold))
            .frame(width: 44, height: 44)
            .foregroundStyle(monitor.isExternalRoute ? .white : .white.opacity(0.80))
            .allowsHitTesting(false)
            .background {
                HiddenAirPlayRoutePicker()
                    .frame(width: 44, height: 44)
            }
            .overlay(alignment: .top) {
                if monitor.isExternalRoute, let name = monitor.deviceName, !name.isEmpty {
                    Text(name)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.66))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(maxWidth: 180)
                        .offset(y: 40)
                        .allowsHitTesting(false)
                }
            }
            .onAppear {
                monitor.refreshRoute()
            }
    }
}

/// Shows the user's custom profile photo if chosen, or the Sur Music brand icon by default.
struct UserAvatarCircleView: View {
    var avatarData: Data?
    var size: CGFloat = 38

    var body: some View {
        Group {
            if let avatarData, let uiImage = UIImage(data: avatarData) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                Image("SurMusicBrand")
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(
            Circle()
                .strokeBorder(.white.opacity(0.32), lineWidth: 1)
        )
    }
}
