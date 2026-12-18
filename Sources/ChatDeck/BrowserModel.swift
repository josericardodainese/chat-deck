import AppKit
import ApplicationServices
import Darwin
import Foundation
import Security
import SwiftUI
import WebKit
import ChatDeckCore

private enum BrowserError: LocalizedError {
    case chromeUnavailable, invalidSignature, unsafeProfile, unknownProcess, profileInUse, tooNarrow, accessibility, windowUnavailable
    var errorDescription: String? {
        switch self {
        case .chromeUnavailable: return "Google Chrome estável não encontrado. Instale-o pelo site oficial."
        case .invalidSignature: return "A assinatura do Chrome não pôde ser validada. O navegador não foi iniciado."
        case .unsafeProfile: return "O diretório de perfil não é seguro. Nenhum dado foi removido."
        case .unknownProcess: return "Não foi possível confirmar a identidade da janela Chrome. Feche a instância deste perfil e tente novamente."
        case .profileInUse: return "O Chrome ainda está usando o perfil. Feche suas janelas/saia dessa instância e tente novamente."
        case .tooNarrow: return "Não há espaço suficiente nesta tela para todas as janelas."
        case .accessibility: return "Permita Acessibilidade para o ChatDeck somente se desejar organização automática e contador de não lidas."
        case .windowUnavailable: return "Uma janela ainda não está disponível para organização."
        }
    }
}

private struct BrowserProcessRecord: Codable {
    let pid: Int32
    let launchDate: Date
}

private enum Chrome {
    static let bundleID = "com.google.Chrome"
    static func verifiedBundle() throws -> URL {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { throw BrowserError.chromeUnavailable }
        // Official Google Chrome stable identity. Do not start a substitute or unsigned browser.
        let requirementText = #"anchor apple generic and identifier "com.google.Chrome" and certificate leaf[subject.OU] = "EQHXZ8M8AV""#
        let flags = SecCSFlags(rawValue: 0)
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(url as CFURL, flags, &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirementText as CFString, flags, &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else { throw BrowserError.invalidSignature }
        return url
    }
    static func launch(url: URL, directory: URL) async throws -> NSRunningApplication {
        guard Panel.isWebURL(url) else { throw BrowserError.unsafeProfile }
        let chrome = try verifiedBundle()
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.allowsRunningApplicationSubstitution = false
        config.addsToRecentItems = false
        // App mode: a window without address bar or tabs. Skipping the first-run
        // screens only avoids the "sign in to Chrome" welcome; nothing is disabled.
        config.arguments = ["--user-data-dir=" + directory.path, "--no-first-run", "--no-default-browser-check",
                            "--app=" + url.absoluteString]
        return try await NSWorkspace.shared.openApplication(at: chrome, configuration: config)
    }
}

private struct BrowserProfiles {
    private let fm = FileManager.default
    // Outside Library/Application Support so Chromium keeps its derived cache
    // in the profile itself (not a separate Library/Caches tree).
    private var root: URL {
        fm.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ChatDeck", isDirectory: true)
            .appendingPathComponent("BrowserProfiles", isDirectory: true)
    }
    func directory(_ id: UUID) throws -> URL {
        let container = root.deletingLastPathComponent()
        for dir in [container, root] {
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
            try verifyDirectory(dir)
        }
        let url = root.appendingPathComponent(id.uuidString, isDirectory: true)
        if fm.fileExists(atPath: url.path) { try verifyDirectory(url) }
        else { try fm.createDirectory(at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]); try verifyDirectory(url) }
        return url
    }
    private func verifyDirectory(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true,
              url.resolvingSymlinksInPath().path == url.standardizedFileURL.path else { throw BrowserError.unsafeProfile }
    }
    // Chrome's singleton lock is a symlink of the form hostname-PID. Never trust
    // a lock's PID to signal a process; use it only to refuse unsafe deletion.
    func lockPID(_ dir: URL) throws -> Int32? {
        let lock = dir.appendingPathComponent("SingletonLock")
        var info = stat()
        if lstat(lock.path, &info) != 0 {
            if errno == ENOENT { return nil }
            throw BrowserError.unsafeProfile
        }
        guard let target = try? fm.destinationOfSymbolicLink(atPath: lock.path),
              let pid = ProfileLock.pid(target) else { throw BrowserError.profileInUse }
        return pid
    }
    func inUse(_ dir: URL) throws -> Bool {
        guard let pid = try lockPID(dir) else { return false }
        if Darwin.kill(pid, 0) == 0 { return true }
        return errno != ESRCH
    }
    func remove(_ id: UUID) throws {
        let dir = try directory(id)
        guard try !inUse(dir) else { throw BrowserError.profileInUse }
        try verifyDirectory(dir)
        try fm.removeItem(at: dir)
    }
    func IDs() throws -> Set<UUID> {
        if !fm.fileExists(atPath: root.path) { return [] }
        try verifyDirectory(root.deletingLastPathComponent())
        try verifyDirectory(root)
        let children = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        return Set(children.compactMap { UUID(uuidString: $0.lastPathComponent) })
    }
}

private enum WindowAccess {
    static var allowed: Bool { AXIsProcessTrusted() }
    static func request() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
    static func windows(_ app: NSRunningApplication) -> [AXUIElement] {
        guard allowed else { return [] }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }
    static func title(_ window: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
    static func move(_ window: AXUIElement, to frame: CGRect) -> Bool {
        var point = frame.origin
        var size = frame.size
        guard let position = AXValueCreate(.cgPoint, &point), let dimensions = AXValueCreate(.cgSize, &size) else { return false }
        _ = AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        let resized = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions) == .success
        let moved = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position) == .success
        return resized && moved
    }
}

@MainActor
final class BrowserModel: ObservableObject {
    @Published private(set) var panels: [Panel] = []
    @Published private(set) var running: Set<UUID> = []
    @Published private(set) var badges: [UUID: Int] = [:]
    @Published private(set) var pending: Set<UUID> = []
    @Published private(set) var busy: Set<UUID> = []
    @Published var error: String?
    @Published private(set) var legacyWarning: String?
    @Published private(set) var accessibility = false
    private let storage = DeckStorage()
    private let profiles = BrowserProfiles()
    private var records: [UUID: BrowserProcessRecord] = [:]
    private let defaults = UserDefaults.standard
    private let processKey = "chatdeck.browser.processes.v1"
    private let pendingKey = "chatdeck.browser.pendingRemoval.v1"
    private var timer: Timer?
    private var arranging = false

    init() {
        panels = storage.load()
        if let data = defaults.data(forKey: processKey),
           let saved = try? JSONDecoder().decode([UUID: BrowserProcessRecord].self, from: data) { records = saved }
        if let ids = defaults.stringArray(forKey: pendingKey) {
            pending = Set(ids.compactMap(UUID.init(uuidString:)))
        }
        panels.removeAll { pending.contains($0.id) }
        if panels.isEmpty { panels = [Panel(name: "Chat 1")] }
        save()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        // Old OAuth and WebKit data are no longer needed. No secrets are read.
        Task { @MainActor [weak self] in await self?.purgeLegacyData() }
        Task { @MainActor [weak self] in await self?.retryCleanup() }
    }
    private func save() {
        storage.save(panels)
        if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: processKey) }
        defaults.set(pending.map(\.uuidString), forKey: pendingKey)
    }
    private func registeredApp(_ id: UUID) -> NSRunningApplication? {
        guard let record = records[id], let app = NSRunningApplication(processIdentifier: record.pid),
              !app.isTerminated, app.bundleIdentifier == Chrome.bundleID, app.launchDate == record.launchDate else { return nil }
        return app
    }
    private func application(_ id: UUID) -> NSRunningApplication? {
        guard let app = registeredApp(id), let record = records[id] else { return nil }
        // Bind the process identity to this profile, not a different Chrome instance.
        guard let dir = try? profiles.directory(id), let pid = try? profiles.lockPID(dir), pid == record.pid else { return nil }
        return app
    }
    func add() {
        var index = 1
        while panels.contains(where: { $0.name == "Chat \(index)" }) { index += 1 }
        panels.append(Panel(name: "Chat \(index)"))
        save()
    }
    func update(id: UUID, name: String, address: String) -> Bool {
        guard let url = Panel.address(address), let index = panels.firstIndex(where: { $0.id == id }) else {
            error = "Use um endereço HTTPS válido, sem usuário ou senha na URL."; return false
        }
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !label.isEmpty { panels[index].name = label }
        panels[index].url = url
        save()
        return true
    }
    func open(_ panel: Panel) async {
        guard !busy.contains(panel.id), !pending.contains(panel.id), panels.contains(where: { $0.id == panel.id }) else { return }
        error = nil
        busy.insert(panel.id)
        defer {
            busy.remove(panel.id); refresh()
            if !arranging, WindowAccess.allowed, error == nil { arrange() }
        }
        do {
            let dir = try profiles.directory(panel.id)
            if let app = application(panel.id) {
                app.activate(options: [.activateAllWindows])
                // Existing Chrome window is intentionally not navigated via script.
                return
            }
            guard registeredApp(panel.id) == nil, try !profiles.inUse(dir) else { throw BrowserError.unknownProcess }
            // Launch as genuine, signed Chrome. No JS injection, cookie access, proxy,
            // debug protocol, auth bypass, insecure flags or browser policy changes.
            let app = try await Chrome.launch(url: panel.url, directory: dir)
            guard let date = app.launchDate, app.bundleIdentifier == Chrome.bundleID else { throw BrowserError.unknownProcess }
            records[panel.id] = BrowserProcessRecord(pid: app.processIdentifier, launchDate: date)
            save()
            // Chrome creates the singleton lock asynchronously.
            for _ in 0..<30 {
                // With Accessibility, also wait for the window so it can be arranged.
                if let app = application(panel.id), !WindowAccess.allowed || !WindowAccess.windows(app).isEmpty { return }
                try await Task.sleep(nanoseconds: 250_000_000)
            }
            throw BrowserError.unknownProcess
        } catch { self.error = error.localizedDescription }
    }
    func openAll() async {
        guard !arranging else { return }
        arranging = true
        let display = NSApp.keyWindow?.screen ?? NSScreen.main
        for panel in panels { await open(panel) }
        arranging = false
        if accessibility { arrange(on: display) }
    }
    func requestAccessibility() { WindowAccess.request(); refresh() }
    func arrange(on screen: NSScreen? = nil) {
        guard WindowAccess.allowed else { error = BrowserError.accessibility.localizedDescription; return }
        guard let target = screen ?? NSApp.keyWindow?.screen ?? NSScreen.main,
              let primary = NSScreen.screens.first else { return }
        let visible = target.visibleFrame
        let active = panels.compactMap { panel -> (Panel, NSRunningApplication)? in
            guard let app = application(panel.id) else { return nil }
            return (panel, app)
        }
        guard !active.isEmpty else { error = BrowserError.windowUnavailable.localizedDescription; return }
        let gap = 8.0
        let total = Double(visible.width) - gap * Double(active.count - 1)
        guard total >= 300 * Double(active.count) else { error = BrowserError.tooNarrow.localizedDescription; return }
        let widths = DeckLayout.widths(weights: active.map { $0.0.weight }, available: total, minimum: 300)
        var x = visible.minX
        let y = primary.frame.maxY - visible.maxY
        var failed = false
        for (index, item) in active.enumerated() {
            guard let window = WindowAccess.windows(item.1).first else { failed = true; x += CGFloat(widths[index] + gap); continue }
            let frame = CGRect(x: x, y: y, width: CGFloat(widths[index]), height: visible.height)
            if !WindowAccess.move(window, to: frame) { failed = true }
            x += CGFloat(widths[index] + gap)
        }
        if failed { error = BrowserError.windowUnavailable.localizedDescription }
    }
    func refresh() {
        accessibility = WindowAccess.allowed
        var live = Set<UUID>()
        var counts: [UUID: Int] = [:]
        for panel in panels {
            if let app = application(panel.id) {
                live.insert(panel.id)
                if Panel.supportsUnreadCount(panel.url), accessibility {
                    // Read only window titles, never address bar, DOM or chat contents.
                    let titles = WindowAccess.windows(app).compactMap(WindowAccess.title)
                    let gmail = panel.url.host?.lowercased() == "mail.google.com"
                    if let count = titles.compactMap({ UnreadCount.fromTitle($0, gmail: gmail) }).max() { counts[panel.id] = count }
                }
            }
        }
        running = live
        badges = counts
        NSApplication.shared.dockTile.badgeLabel = UnreadCount.dockLabel(Array(counts.values))
    }
    func remove(_ panel: Panel) async {
        guard !busy.contains(panel.id), panels.contains(where: { $0.id == panel.id }) else { return }
        // Persist intent before closing: interrupted cleanup must not restore the panel.
        pending.insert(panel.id)
        panels.removeAll { $0.id == panel.id }
        if panels.isEmpty { panels.append(Panel(name: "Chat 1")) }
        save()
        if let app = application(panel.id) { _ = app.terminate() } // graceful only
        await retryCleanup()
    }
    func retryCleanup() async {
        let activeIDs = Set(panels.map(\.id))
        if let orphaned = try? profiles.IDs() { pending.formUnion(orphaned.subtracting(activeIDs)) }
        save()
        for id in Array(pending) {
            guard !busy.contains(id) else { continue }
            busy.insert(id)
            var removed = false
            for _ in 0..<20 {
                do {
                    if registeredApp(id) != nil { throw BrowserError.profileInUse }
                    try profiles.remove(id)
                    removed = true
                    break
                } catch { try? await Task.sleep(nanoseconds: 250_000_000) }
            }
            if removed {
                pending.remove(id); records.removeValue(forKey: id); save()
            } else {
                error = "A exclusão de um perfil ficou pendente. Saia da instância Chrome correspondente e clique em Tentar limpar."
            }
            busy.remove(id)
        }
        refresh()
    }
    func purgeLegacyData() async {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "dev.josericardodainese.chatdeck.google",
                                    kSecAttrSynchronizable as String: false]
        let status = SecItemDelete(query as CFDictionary)
        var failed = status != errSecSuccess && status != errSecItemNotFound
        // WebKit's static store APIs crash if WebKit was never initialized on the main thread;
        // creating any WebKit object here does that without touching disk.
        _ = WKWebsiteDataStore.nonPersistent()
        for id in await WKWebsiteDataStore.allDataStoreIdentifiers {
            do { try await WKWebsiteDataStore.remove(forIdentifier: id) }
            catch { failed = true }
        }
        legacyWarning = failed ? "Não foi possível eliminar todos os dados de versões anteriores. Tente novamente." : nil
    }
}
