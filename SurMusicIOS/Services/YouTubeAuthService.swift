import Foundation
import Observation
import SwiftUI
import WebKit

/// Optional user opt-in YouTube Music sign-in stored exclusively in Apple Keychain.
/// Never stores session cookies in UserDefaults.
@MainActor
@Observable
final class YouTubeAuthService {
    static let shared = YouTubeAuthService()

    private enum KeychainAccounts {
        static let ytCookie = "surmusic.ios.yt.cookie"
        static let ytSapisid = "surmusic.ios.yt.sapisid"
    }

    var isSignedIn: Bool = false
    var statusMessage: String?

    private var cookieHeader: String = ""
    private var sapisid: String = ""

    private init() {
        let savedCookie = KeychainStore.load(account: KeychainAccounts.ytCookie) ?? ""
        let savedSapisid = KeychainStore.load(account: KeychainAccounts.ytSapisid) ?? ""
        self.cookieHeader = savedCookie
        self.sapisid = savedSapisid
        self.isSignedIn = !savedCookie.isEmpty && !savedSapisid.isEmpty

        let initialCookie = isSignedIn ? savedCookie : nil
        let initialSapisid = isSignedIn ? savedSapisid : nil
        Task {
            await LastWaveOnlineService.shared.updateYouTubeAuth(cookie: initialCookie, sapisid: initialSapisid)
        }
    }

    @discardableResult
    func completeSignIn(cookies: [HTTPCookie]) -> Bool {
        let ytCookies = cookies.filter {
            $0.domain.contains("youtube.com") || $0.domain.contains("google.com")
        }
        guard let sapisidCookie = ytCookies.first(where: { $0.name == "SAPISID" || $0.name == "__Secure-3PAPISID" }),
              !sapisidCookie.value.isEmpty else {
            return false
        }

        let header = ytCookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        cookieHeader = header
        sapisid = sapisidCookie.value
        isSignedIn = true

        KeychainStore.save(header, account: KeychainAccounts.ytCookie)
        KeychainStore.save(sapisidCookie.value, account: KeychainAccounts.ytSapisid)
        statusMessage = "Signed in to YouTube Music (stored in Keychain)."

        Task {
            await LastWaveOnlineService.shared.updateYouTubeAuth(cookie: header, sapisid: sapisidCookie.value)
        }
        return true
    }

    func signOut() {
        cookieHeader = ""
        sapisid = ""
        isSignedIn = false
        KeychainStore.delete(account: KeychainAccounts.ytCookie)
        KeychainStore.delete(account: KeychainAccounts.ytSapisid)
        statusMessage = "Signed out of YouTube Music."

        Task {
            await LastWaveOnlineService.shared.updateYouTubeAuth(cookie: nil, sapisid: nil)
        }
    }
}

/// Optional sign-in sheet using an ephemeral WKWebView with clear privacy disclosure.
struct YouTubeMusicSignInSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var captured = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(Color.surAccent)
                        .font(.subheadline)
                        .padding(.top, 2)
                    Text("Optional sign-in: Your YouTube Music session cookie is stored only in Apple Keychain on this device (never UserDefaults) and sent solely to youtube.com / music.youtube.com to unlock age-restricted or Premium audio.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.secondary.opacity(0.08))

                YouTubeSignInWebView { cookies in
                    if !captured, YouTubeAuthService.shared.completeSignIn(cookies: cookies) {
                        captured = true
                        Haptics.light()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Sign in to YouTube Music")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

private struct YouTubeSignInWebView: UIViewRepresentable {
    let onCookies: ([HTTPCookie]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCookies: onCookies)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        if let url = URL(string: "https://music.youtube.com") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onCookies: ([HTTPCookie]) -> Void

        init(onCookies: @escaping ([HTTPCookie]) -> Void) {
            self.onCookies = onCookies
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                DispatchQueue.main.async {
                    self?.onCookies(cookies)
                }
            }
        }
    }
}
