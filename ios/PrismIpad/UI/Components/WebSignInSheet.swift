import SwiftUI
import WebKit

/// In-app Google sign-in: loads Google's own account page in an isolated (non-persistent)
/// web view and, once the redirect lands on music.youtube.com with a signed-in session,
/// hands the YouTube cookies to `AppModel.signIn(cookie:)` (stored in the Keychain).
struct WebSignInSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var statusText = "Loading Google sign-in…"
    @State private var failureText: String?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                WebSignInView(
                    onStatus: { statusText = $0 },
                    onSession: { header in
                        if model.signIn(cookie: header) {
                            dismiss()
                        } else {
                            failureText = "Signed in, but the session could not be saved to the Keychain."
                        }
                    }
                )
                VStack(spacing: 0) {
                    if let failureText {
                        Text(failureText)
                            .font(.caption)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity)
                            .background(Color.red.opacity(0.85))
                    } else {
                        Text(statusText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 5)
                            .frame(maxWidth: .infinity)
                            .background(.bar)
                    }
                }
            }
            .navigationTitle("Sign in with Google")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

struct WebSignInView: UIViewRepresentable {
    let onStatus: (String) -> Void
    let onSession: (String) -> Void

    static let signInURL = URL(
        string: "https://accounts.google.com/ServiceLogin?service=youtube&uilel=3&passive=true&continue=https%3A%2F%2Fmusic.youtube.com%2F&hl=en"
    )
    /// A full Safari user agent: Google refuses account sign-in inside web views that
    /// identify themselves as embedded browsers.
    static let safariUserAgent = "Mozilla/5.0 (iPad; CPU OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/604.1"

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.customUserAgent = Self.safariUserAgent
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.webView = webView
        if let url = Self.signInURL {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let parent: WebSignInView
        weak var webView: WKWebView?
        private var finished = false
        private var pollAttempts = 0

        init(_ parent: WebSignInView) {
            self.parent = parent
            super.init()
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            guard !finished else { return }
            let host = webView.url?.host?.lowercased() ?? ""
            if host == "music.youtube.com" {
                parent.onStatus("Loading YouTube Music…")
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !finished else { return }
            let host = webView.url?.host?.lowercased() ?? ""
            if host == "music.youtube.com" {
                parent.onStatus("Checking your session…")
                pollAttempts = 0
                pollForCookies(webView: webView)
            } else if host.hasSuffix("google.com") {
                parent.onStatus("Sign in with your Google account")
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handle(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handle(error)
        }

        private func handle(_ error: Error) {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
            guard !finished else { return }
            parent.onStatus("Couldn't load the sign-in page. Check your connection and try again.")
        }

        private func pollForCookies(webView: WKWebView) {
            guard !finished else { return }
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self, !self.finished else { return }
                if let header = Self.sessionCookieHeader(from: cookies) {
                    self.finished = true
                    self.parent.onSession(header)
                    return
                }
                self.pollAttempts += 1
                if self.pollAttempts < 12 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                        self?.pollForCookies(webView: webView)
                    }
                } else {
                    self.parent.onStatus("Finish signing in with Google to continue.")
                }
            }
        }

        /// Builds a Cookie header from the youtube.com cookies in the web view's cookie store.
        /// Returns nil until the signed-in Google session cookies are present.
        static func sessionCookieHeader(from cookies: [HTTPCookie]) -> String? {
            let relevant = cookies.filter { cookie in
                let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                return domain == "youtube.com" || domain == "music.youtube.com" || domain.hasSuffix(".youtube.com")
            }
            let names = Set(relevant.map(\.name))
            let hasAuth = names.contains("SAPISID")
                || names.contains("__Secure-3PAPISID")
                || names.contains("SID")
                || names.contains("__Secure-1PSID")
                || names.contains("__Secure-3PSID")
            guard hasAuth else { return nil }
            let pairs = relevant
                .filter { !$0.name.isEmpty && !$0.value.isEmpty }
                .sorted { $0.name < $1.name }
                .map { "\($0.name)=\($0.value)" }
            guard !pairs.isEmpty else { return nil }
            return pairs.joined(separator: "; ")
        }

        /// Google's account chooser sometimes opens links in a new window; load them in the same view.
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }
    }
}
