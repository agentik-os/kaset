import SwiftUI
import WebKit

struct BandcampSignInSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let account = BandcampAccount.shared
    @State private var isChecking = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(String(localized: "Sign in to Bandcamp"), systemImage: "record.circle")
                    .font(.headline)
                Spacer()
                if self.isChecking {
                    ProgressView()
                        .controlSize(.small)
                }
                Button(String(localized: "Cancel")) {
                    self.dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(12)
            Divider()
            BandcampSignInWebView(dataStore: self.account.dataStore) {
                await self.checkSession()
            }
            Divider()
            Text(String(localized: "Kaset reads your purchases, wishlist and follows, and can add to your wishlist or follow artists. It never buys anything."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(10)
        }
        .frame(width: 520, height: 680)
    }

    private func checkSession() async {
        guard !self.isChecking else { return }
        self.isChecking = true
        defer { self.isChecking = false }
        await self.account.refresh()
        if self.account.isSignedIn {
            self.dismiss()
        }
    }
}

struct BandcampSignInWebView: NSViewRepresentable {
    let dataStore: WKWebsiteDataStore
    let onNavigation: @MainActor () async -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onNavigation: self.onNavigation)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = self.dataStore
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = BandcampClient.userAgent
        #if DEBUG
            webView.isInspectable = true
        #endif
        if let url = URL(string: "https://bandcamp.com/login") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateNSView(_: WKWebView, context _: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        let onNavigation: @MainActor () async -> Void

        init(onNavigation: @escaping @MainActor () async -> Void) {
            self.onNavigation = onNavigation
        }

        func webView(_ webView: WKWebView, didFinish _: WKNavigation!) {
            guard let url = webView.url, url.host?.hasSuffix("bandcamp.com") == true,
                  !url.path.hasPrefix("/login")
            else { return }
            Task {
                await self.onNavigation()
            }
        }
    }
}
