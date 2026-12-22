import InitBooksCore
import SwiftUI
import WebKit

/// Visible in-app WKWebView so the user can complete verification and tap `use page`.
public struct AsuraWebVerificationView: View {
    public let url: URL
    public let onVerifiedPage: (String, [AsuraNovelSummary]) -> Void
    public let onClose: () -> Void

    @State private var webView = WKWebView()
    @State private var pageTitle = "loading..."

    public init(
        url: URL,
        onVerifiedPage: @escaping (String, [AsuraNovelSummary]) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.url = url
        self.onVerifiedPage = onVerifiedPage
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("close", action: onClose)
                    .font(TerminalTheme.mono(12, weight: .semibold))
                    .foregroundStyle(TerminalTheme.dimText)
                Spacer()
                Text(pageTitle)
                    .font(TerminalTheme.mono(11))
                    .foregroundStyle(TerminalTheme.dimText)
                    .lineLimit(1)
                Spacer()
                Button("use page") {
                    extractAndSyncCookies()
                }
                .font(TerminalTheme.mono(12, weight: .bold))
                .foregroundStyle(TerminalTheme.accentOrange)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(TerminalTheme.background)

            WebViewContainer(webView: webView, url: url, pageTitle: $pageTitle)
        }
        .background(TerminalTheme.background.ignoresSafeArea())
    }

    @MainActor
    private func extractAndSyncCookies() {
        let js = """
        (() => {
          const seen = new Set();
          const items = [];
          document.querySelectorAll('a[href]').forEach(a => {
            const href = a.href || '';
            if (!href || href.includes('/chapter') || href.includes('#') || seen.has(href)) return;
            const img = a.querySelector('img') || a.closest('article,div,li')?.querySelector('img');
            if (!img) return;
            const src = img.currentSrc || img.src || img.getAttribute('data-src') || '';
            if (!src || src.includes('logo') || src.includes('icon')) return;
            const heading = a.querySelector('h1,h2,h3,h4,span,p') || a.closest('article,div,li')?.querySelector('h1,h2,h3,h4');
            const title = (heading?.innerText || img.alt || a.innerText || '').trim();
            if (!title) return;
            seen.add(href);
            items.push({ href, title, cover: src });
          });
          return JSON.stringify({ html: document.documentElement.outerHTML, items });
        })()
        """
        webView.evaluateJavaScript(js) { result, error in
            let jsonStr = (result as? String) ?? ""
            struct Payload: Decodable {
                struct Item: Decodable {
                    let href: String
                    let title: String
                    let cover: String
                }
                let html: String
                let items: [Item]
            }
            let decoded = jsonStr.data(using: .utf8).flatMap { try? JSONDecoder().decode(Payload.self, from: $0) }
            let html = decoded?.html ?? ""
            let summaries: [AsuraNovelSummary] = (decoded?.items ?? []).compactMap { item in
                guard let seriesURL = URL(string: item.href) else { return nil }
                return AsuraNovelSummary(
                    title: item.title,
                    description: "",
                    coverURL: URL(string: item.cover),
                    seriesURL: seriesURL
                )
            }

            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
                for cookie in cookies {
                    HTTPCookieStorage.shared.setCookie(cookie)
                }
                Task { @MainActor in
                    if !html.isEmpty || !summaries.isEmpty {
                        onVerifiedPage(html, summaries)
                    } else {
                        pageTitle = error?.localizedDescription ?? "failed to read page"
                    }
                }
            }
        }
    }
}

private struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    let url: URL
    @Binding var pageTitle: String

    func makeCoordinator() -> Coordinator {
        Coordinator(pageTitle: $pageTitle)
    }

    func makeUIView(context: Context) -> WKWebView {
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        @Binding var pageTitle: String

        init(pageTitle: Binding<String>) {
            self._pageTitle = pageTitle
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            pageTitle = webView.title ?? "ready"
        }
    }
}
