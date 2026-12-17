import AppKit
import SwiftUI
import WebKit
import ChatDeckCore

@MainActor
final class WebPane: NSObject, ObservableObject, Identifiable, WKNavigationDelegate, WKUIDelegate {
    let id: UUID
    @Published var panel: Panel
    @Published private(set) var unread = 0
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var currentURL: URL?
    let webView: WKWebView
    var onChange: (() -> Void)?
    var onUnread: (() -> Void)?
    private var observations: [NSKeyValueObservation] = []
    private var timer: Timer?
    private var checking = false
    private var active = true
    private var pollGeneration = 0

    init(panel: Panel) {
        var sanitized = panel
        sanitized.zoom = min(1.5, max(0.5, panel.zoom.isFinite ? panel.zoom : 0.85))
        self.panel = sanitized
        id = panel.id
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: panel.id)
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.pageZoom = CGFloat(sanitized.zoom)
        webView.allowsBackForwardNavigationGestures = true
        observations = [
            webView.observe(\.url, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.captureURL() }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.loading = self.webView.isLoading
                }
            },
            webView.observe(\.title, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.captureUnread() }
            }
        ]
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.captureUnread() }
        }
        navigate(panel.url)
    }

    func navigate(_ requested: URL) {
        guard let url = Panel.secure(requested) else { return }
        error = nil
        panel.url = url
        onChange?()
        webView.load(URLRequest(url: url))
    }

    func rename(_ name: String) {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { panel.name = value; onChange?() }
    }

    func zoom(_ amount: Double) {
        panel.zoom = min(1.5, max(0.5, (amount * 100).rounded() / 100))
        webView.pageZoom = CGFloat(panel.zoom)
        onChange?()
    }

    func reload() {
        error = nil
        if webView.url == nil { navigate(panel.url) } else { webView.reload() }
    }

    private func captureURL() {
        guard active, let url = webView.url, Panel.isSecureWebURL(url) else { return }
        currentURL = url
        // Login redirects can contain temporary tokens. Restore the actual destination instead.
        guard !Panel.isGoogleLogin(url), panel.url != url else { return }
        panel.url = url
        onChange?()
    }

    private func setUnread(_ count: Int) {
        guard active, count != unread else { return }
        unread = count
        onUnread?()
    }

    private func captureUnread() {
        guard active, !checking, !webView.isLoading else { return }
        let titleCount = UnreadCount.fromTitle(webView.title ?? "")
        if let titleCount { setUnread(titleCount); return }
        guard webView.url?.host?.lowercased() == "chat.google.com" else {
            setUnread(0)
            return
        }
        // Best effort: count only a single explicit aggregate unread label, not individual rows.
        // No conversation content, cookies or credentials are read or transmitted.
        checking = true
        let generation = pollGeneration
        let script = """
        (() => {
          const labels = [...document.querySelectorAll('[aria-label]')]
            .map(el => el.getAttribute('aria-label') || '');
          const counts = labels.map(label => {
            const m = label.match(/^\\s*(\\d+)\\s+(?:unread messages?|mensagens? n[aã]o lidas?)\\s*$/i);
            return m ? Number(m[1]) : null;
          }).filter(n => n !== null && Number.isFinite(n));
          return counts.length === 1 ? counts[0] : null;
        })()
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            Task { @MainActor in
                guard let self else { return }
                self.checking = false
                guard self.active, self.pollGeneration == generation else { return }
                self.setUnread((result as? NSNumber)?.intValue ?? 0)
            }
        }
    }

    func stop() {
        active = false
        timer?.invalidate()
        timer = nil
        observations.removeAll()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        pollGeneration += 1
        error = nil
        setUnread(0)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        captureURL()
        captureUnread()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showError(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showError(error)
    }

    private func showError(_ failure: Error) {
        guard (failure as NSError).code != NSURLErrorCancelled else { return }
        error = failure.localizedDescription
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        error = "O processo da página foi encerrado. Recarregue para continuar."
        setUnread(0)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if url.scheme == "about" || Panel.isSecureWebURL(url) { decisionHandler(.allow) }
        else if Panel.isWebURL(url) {
            // Never load plain HTTP inside an authenticated profile; hand top-level links to the browser.
            if action.targetFrame?.isMainFrame ?? true { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
        } else {
            // Do not automatically launch arbitrary custom protocols from a page.
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil, let url = action.request.url, Panel.isWebURL(url) {
            if let host = url.host?.lowercased(), host == "google.com" || host.hasSuffix(".google.com") {
                webView.load(action.request)
            } else {
                NSWorkspace.shared.open(url)
            }
        }
        return nil
    }
}
