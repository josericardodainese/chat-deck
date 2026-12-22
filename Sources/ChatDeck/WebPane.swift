import AppKit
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
    @Published private(set) var favicon: NSImage?
    @Published private(set) var canGoBack = false
    let webView: WKWebView
    var onChange: (() -> Void)?
    var onUnread: (() -> Void)?
    private var observations: [NSKeyValueObservation] = []
    private var timer: Timer?
    private var checking = false
    private var faviconURL: URL?
    private var faviconCache: [URL: NSImage] = [:]
    private var pollGeneration = 0
    private var active = true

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
        webView.customUserAgent = Self.safariUserAgent
        webView.pageZoom = CGFloat(sanitized.zoom)
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true

        observations = [
            webView.observe(\.url, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.captureURL() }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.loading = self.webView.isLoading
                    self.canGoBack = self.webView.canGoBack
                }
            },
            webView.observe(\.title, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.captureUnread() }
            }
        ]
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.captureUnread()
            }
        }
        navigate(panel.url)
    }

    func setZen(_ enabled: Bool) {
        panel.zen = enabled
        onChange?()
        applyZenMode()
    }

    private static var safariUserAgent: String {
        let version = Bundle(path: "/Applications/Safari.app")?
            .object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let parts = version?.split(separator: ".").map(String.init) ?? []
        let release = parts.count >= 2 ? "\(parts[0]).\(parts[1])" : (parts.first ?? "17.0")
        return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(release) Safari/605.1.15"
    }

    func navigate(_ url: URL) {
        guard active, Panel.isWebURL(url) else {
            error = "Somente endereços HTTPS válidos são permitidos."
            return
        }
        error = nil
        panel.url = url
        onChange?()
        webView.load(URLRequest(url: url))
    }

    func rename(_ name: String) {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty {
            panel.name = value
            onChange?()
        }
    }

    func setAppearance(icon: String, showName: Bool, iconImage: Data?) {
        panel.icon = icon
        panel.iconImage = iconImage
        panel.showName = showName
        onChange?()
    }

    var customIconImage: NSImage? {
        panel.iconImage.flatMap { NSImage(data: $0) }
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

    func goBack() { webView.goBack() }

    func stop() {
        active = false
        timer?.invalidate()
        timer = nil
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
    }

    private func captureURL() {
        guard active, let url = webView.url, Panel.isWebURL(url) else { return }
        currentURL = url
    }

    private func setUnread(_ count: Int) {
        guard active, count != unread else { return }
        unread = count
        onUnread?()
    }


    private func captureFavicon() {
        guard active, !webView.isLoading else { return }
        let script = #"""
        (() => {
          const icons = Array.from(document.querySelectorAll('link[rel~="icon" i],link[rel="shortcut icon" i],link[rel~="apple-touch-icon" i]'));
          if (!icons.length) return null;
          const score = (icon) => {
            const sizes = (icon.getAttribute('sizes') || '').split(/\s+/);
            let best = 0;
            sizes.forEach((size) => {
              const value = parseInt(size.split('x')[0], 10);
              if (!Number.isNaN(value)) best = Math.max(best, value);
            });
            if (/apple-touch-icon/i.test(icon.getAttribute('rel') || '')) best += 1000;
            return best;
          };
          icons.sort((a, b) => score(a) - score(b));
          return icons[icons.length - 1].href;
        })()
        """#
        webView.evaluateJavaScript(script) { result, _ in
            Task { @MainActor in
                guard self.active,
                      let value = result as? String,
                      let url = URL(string: value),
                      Panel.isWebURL(url),
                      url != self.faviconURL else { return }
                self.faviconURL = url
                if let cached = self.faviconCache[url] {
                    self.favicon = cached
                    return
                }
                Task {
                    guard let (data, response) = try? await URLSession.shared.data(from: url),
                          let http = response as? HTTPURLResponse,
                          (200..<300).contains(http.statusCode),
                          let image = NSImage(data: data) else { return }
                    await MainActor.run {
                        guard self.active, self.faviconURL == url else { return }
                        self.faviconCache[url] = image
                        self.favicon = image
                    }
                }
            }
        }
    }

    private func captureUnread() {
        guard active, !checking, !webView.isLoading else { return }
        let url = webView.url ?? panel.url
        guard Panel.supportsUnreadCount(url) else {
            setUnread(0)
            return
        }
        let gmail = url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) == "mail.google.com"
        if let titleCount = UnreadCount.fromTitle(webView.title ?? "", gmail: gmail) {
            setUnread(titleCount)
            return
        }
        guard Panel.isGoogleChat(url) else {
            setUnread(0)
            return
        }

        // Google Chat no longer exposes its unread total in document.title. The
        // sidebar stores it in locale-independent data-section-type blocks: 1 is
        // Direct messages and 2 is Spaces. Read only those numeric count nodes;
        // conversation names, previews and message contents are not touched.
        checking = true
        let generation = pollGeneration
        let script = #"""
        (() => {
          const sectionBadge = (section) => {
            const toggle = section.querySelector('[role="button"][aria-labelledby][aria-controls]');
            const ids = toggle ? toggle.getAttribute('aria-labelledby').trim().split(/\s+/) : [];
            return ids.length > 1 ? document.getElementById(ids[ids.length - 1]) : null;
          };
          const legacyBadge = (group) => {
            const heading = group.querySelector('span[role="heading"]');
            return heading && heading.nextElementSibling;
          };
          const read = (sections, badgeOf) => {
            let total = 0;
            let numeric = false;
            sections.forEach((section) => {
              const badge = badgeOf(section);
              if (!badge) return;
              const count = parseInt((badge.textContent || '').replace(/[^0-9]/g, ''), 10);
              if (!Number.isNaN(count)) {
                numeric = true;
                total += count;
              }
            });
            return { total, numeric };
          };
          let sections = Array.from(document.querySelectorAll('[data-section-type="1"],[data-section-type="2"]'));
          let result = read(sections, sectionBadge);
          if (sections.length === 0) {
            sections = Array.from(document.querySelectorAll('div[data-tooltip="Chat"][role="group"],div[data-tooltip="Spaces"][role="group"]'));
            result = read(sections, legacyBadge);
          }
          const icon = document.querySelector('link[rel~="icon" i]');
          const href = icon ? icon.href : '';
          const hasUnread = /_dot_/.test(href) && !/_no_dot_/.test(href);
          return {
            count: result.total,
            numeric: result.numeric,
            sections: sections.length,
            hasUnread
          };
        })()
        """#
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            Task { @MainActor in
                guard let self else { return }
                self.checking = false
                guard self.active, self.pollGeneration == generation else { return }
                if let values = result as? [String: Any] {
                    let count = (values["count"] as? NSNumber)?.intValue ?? 0
                    let numeric = (values["numeric"] as? NSNumber)?.boolValue ?? false
                    let hasUnread = (values["hasUnread"] as? NSNumber)?.boolValue ?? false
                    self.setUnread(numeric ? count : (hasUnread ? 1 : 0))
                } else {
                    self.setUnread(0)
                }
            }
        }
    }



    private func applyZenMode() {
        webView.evaluateJavaScript(ZenSkin.script(enabled: panel.zen), completionHandler: nil)
    }


    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        pollGeneration += 1
        checking = false
        error = nil
        setUnread(0)
        faviconURL = nil
        favicon = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        captureURL()
        captureUnread()
        captureFavicon()
        canGoBack = webView.canGoBack
        if panel.zen { applyZenMode() }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showError(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showError(error)
    }

    private func showError(_ failure: Error) {
        guard active, (failure as NSError).code != NSURLErrorCancelled else { return }
        error = failure.localizedDescription
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        error = "O processo da página foi encerrado. Recarregue para continuar."
        setUnread(0)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard active, let url = action.request.url else { decisionHandler(.cancel); return }
        if url.absoluteString == "about:blank" || Panel.isWebURL(url) {
            decisionHandler(.allow)
        } else {
            if action.targetFrame?.isMainFrame != false { error = "Navegação bloqueada: somente HTTPS é permitido." }
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard active, let url = response.response.url else { decisionHandler(.cancel); return }
        if url.absoluteString == "about:blank" || Panel.isWebURL(url) {
            decisionHandler(.allow)
        } else {
            if response.isForMainFrame { error = "Redirecionamento inseguro bloqueado." }
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard active, action.targetFrame == nil, let url = action.request.url, Panel.isWebURL(url) else { return nil }
        if let host = url.host?.lowercased(), host == "google.com" || host.hasSuffix(".google.com") {
            // Login and account chooser popups must remain in the same embedded session.
            webView.load(action.request)
        } else if action.navigationType == .linkActivated {
            NSWorkspace.shared.open(url)
        }
        return nil
    }
}
