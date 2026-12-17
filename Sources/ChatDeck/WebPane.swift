import AppKit
import SwiftUI
import WebKit
import ChatDeckCore

@MainActor
final class WebPane: NSObject, ObservableObject, Identifiable, WKNavigationDelegate, WKUIDelegate {
    let id: UUID
    let chat: GoogleAccount
    var isNativeChat: Bool { Panel.isGoogleChat(panel.url) }
    @Published var panel: Panel
    @Published private(set) var unread = 0
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var currentURL: URL?
    @Published private(set) var webView: WKWebView?
    @Published private(set) var googleLoginBlocked = false
    private var networkRulesReady = false
    private var installingRules = false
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
        chat = GoogleAccount(id: panel.id)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: panel.id)
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        self.webView = webView
        super.init()
        chat.onUnread = { [weak self] count in
            guard let self, self.isNativeChat else { return }
            self.setUnread(count)
        }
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
                    self.loading = self.webView?.isLoading ?? false
                }
            },
            webView.observe(\.title, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.captureUnread() }
            }
        ]
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.captureUnread() }
        }
        if !isNativeChat { installNetworkRules() }
    }

    private func installNetworkRules() {
        guard active, !networkRulesReady, !installingRules else { return }
        guard let ruleStore = WKContentRuleListStore.default() else {
            error = "Proteção HTTPS indisponível. Nenhuma página foi carregada."
            return
        }
        installingRules = true
        loading = true
        // Defense in depth: ATS stays enabled; also reject plain HTTP resources
        // from otherwise secure pages before allowing the first load.
        let rules = #"[{"trigger":{"url-filter":"^http://"},"action":{"type":"block"}}]"#
        ruleStore.compileContentRuleList(
            forIdentifier: "ChatDeck.HTTPSOnly.v1", encodedContentRuleList: rules
        ) { [weak self] rule, _ in
            Task { @MainActor in
                guard let self, self.active, let view = self.webView else { return }
                self.installingRules = false
                self.loading = false
                guard let rule else {
                    self.error = "Não foi possível ativar a proteção HTTPS. Nenhuma página foi carregada."
                    return
                }
                view.configuration.userContentController.add(rule)
                self.networkRulesReady = true
                self.navigate(self.panel.url)
            }
        }
    }

    func navigate(_ url: URL) {
        guard active, Panel.isWebURL(url) else {
            error = "Somente endereços HTTPS são permitidos."
            return
        }
        guard !Panel.isGoogleLogin(url) else {
            showGoogleLoginBlock()
            return
        }
        error = nil
        googleLoginBlocked = false
        let wasNative = isNativeChat
        if wasNative && !Panel.isGoogleChat(url) { chat.pause() }
        panel.url = url
        onChange?()
        if isNativeChat {
            webView?.stopLoading()
            currentURL = nil
            if !wasNative { setUnread(0) }
            return
        }
        if wasNative { setUnread(0) }
        guard networkRulesReady else { installNetworkRules(); return }
        webView?.load(URLRequest(url: url))
    }

    private func showGoogleLoginBlock() {
        googleLoginBlocked = true
        error = nil
        loading = false
        setUnread(0)
    }

    func openExternal() {
        let destination = (isNativeChat || googleLoginBlocked) ? URL(string: "https://chat.google.com/")! : (currentURL ?? panel.url)
        guard Panel.isWebURL(destination) else { return }
        NSWorkspace.shared.open(destination)
    }

    func rename(_ name: String) {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { panel.name = value; onChange?() }
    }

    func zoom(_ amount: Double) {
        panel.zoom = min(1.5, max(0.5, (amount * 100).rounded() / 100))
        webView?.pageZoom = CGFloat(panel.zoom)
        onChange?()
    }

    func goBack() {
        if isNativeChat { chat.back() } else { webView?.goBack() }
    }

    func reload() {
        if isNativeChat { Task { await chat.refreshAll() }; return }
        error = nil
        if !networkRulesReady { installNetworkRules(); return }
        if googleLoginBlocked || webView?.url == nil { navigate(panel.url) } else { webView?.reload() }
    }

    private func captureURL() {
        guard active, !isNativeChat, let url = webView?.url, Panel.isWebURL(url) else { return }
        guard !Panel.isGoogleLogin(url) else { return }
        currentURL = url
        // Login redirects can contain temporary tokens. Restore the actual destination instead.
        guard panel.url != url else { return }
        panel.url = url
        onChange?()
    }

    private func setUnread(_ count: Int) {
        guard active, count != unread else { return }
        unread = count
        onUnread?()
    }

    private func captureUnread() {
        guard active, !isNativeChat, !checking, !googleLoginBlocked, let webView, !webView.isLoading else { return }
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
                guard self.active, !self.googleLoginBlocked, self.pollGeneration == generation else { return }
                self.setUnread((result as? NSNumber)?.intValue ?? 0)
            }
        }
    }

    func stop() {
        active = false
        chat.close()
        timer?.invalidate()
        timer = nil
        observations.removeAll()
        if let view = webView {
            view.stopLoading()
            view.navigationDelegate = nil
            view.uiDelegate = nil
            // Stop executing the existing page before the profile is removed.
            view.loadHTMLString("", baseURL: nil)
        }
        webView = nil
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        pollGeneration += 1
        if !googleLoginBlocked { error = nil }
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
        guard active, !googleLoginBlocked, (failure as NSError).code != NSURLErrorCancelled else { return }
        error = failure.localizedDescription
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        error = "O processo da página foi encerrado. Recarregue para continuar."
        setUnread(0)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard active, !isNativeChat, networkRulesReady, let url = action.request.url else { decisionHandler(.cancel); return }
        if Panel.isGoogleLogin(url) {
            if action.targetFrame?.isMainFrame != false { showGoogleLoginBlock() }
            decisionHandler(.cancel)
        } else if url.absoluteString == "about:blank" || Panel.isWebURL(url) {
            decisionHandler(.allow)
        } else {
            if action.targetFrame?.isMainFrame != false { error = "Navegação bloqueada: somente HTTPS é permitido." }
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard active, !isNativeChat, let url = response.response.url else { decisionHandler(.cancel); return }
        if Panel.isGoogleLogin(url) {
            if response.isForMainFrame { showGoogleLoginBlock() }
            decisionHandler(.cancel)
        } else if url.absoluteString == "about:blank" || Panel.isWebURL(url) {
            decisionHandler(.allow)
        } else {
            if response.isForMainFrame { error = "Redirecionamento inseguro bloqueado." }
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if active, !isNativeChat, networkRulesReady, action.targetFrame == nil, let url = action.request.url, Panel.isWebURL(url) {
            if Panel.isGoogleLogin(url) { showGoogleLoginBlock(); return nil }
            if let host = url.host?.lowercased(), host == "google.com" || host.hasSuffix(".google.com") {
                webView.load(action.request)
            } else if action.navigationType == .linkActivated {
                NSWorkspace.shared.open(url)
            }
        }
        return nil
    }
}
