import AppKit
import SwiftUI
import WebKit
import ChatDeckCore

enum DeckLayoutMode: String {
    case automatic, single, split
}

@MainActor
final class DeckModel: ObservableObject {
    @Published private(set) var panes: [WebPane] = []
    @Published private(set) var activePaneID: UUID?
    @Published private(set) var latestUnreadPaneID: UUID?
    @Published private(set) var layoutMode: DeckLayoutMode
    @Published private(set) var railExpandedWidth: Double
    @Published private(set) var railCollapsed: Bool
    @Published private(set) var appTheme: AppTheme
    @Published private(set) var menuBarEnabled: Bool
    private let storage = DeckStorage()
    private let defaults = UserDefaults.standard
    private let layoutModeKey = "chatdeck.layout.mode.v1"
    private let legacySingleColumnKey = "chatdeck.layout.singleColumn.v1"
    private let railWidthKey = "chatdeck.accountRail.width.v1"
    private let railCollapsedKey = "chatdeck.accountRail.collapsed.v1"
    private let themeKey = "chatdeck.theme.v1"
    private let menuBarEnabledKey = "chatdeck.menuBar.enabled.v1"
    private var keyMonitor: Any?
    private weak var mainWindow: NSWindow?
    private var menuBarController: MenuBarController?
    private var unreadSnapshot: [UUID: Int] = [:]
    private var miniRailController: MiniRailController?

    var railWidth: Double { railCollapsed ? 68 : railExpandedWidth }

    init() {
        if let raw = defaults.string(forKey: layoutModeKey), let mode = DeckLayoutMode(rawValue: raw) {
            layoutMode = mode
        } else {
            layoutMode = defaults.bool(forKey: legacySingleColumnKey) ? .single : .automatic
        }
        let storedRailWidth = defaults.double(forKey: railWidthKey)
        railExpandedWidth = storedRailWidth > 0 ? min(240, max(108, storedRailWidth)) : 178
        railCollapsed = defaults.bool(forKey: railCollapsedKey)
        appTheme = defaults.string(forKey: themeKey).flatMap(AppTheme.init(rawValue:)) ?? .terra
        menuBarEnabled = defaults.object(forKey: menuBarEnabledKey) == nil ? true : defaults.bool(forKey: menuBarEnabledKey)
        panes = storage.load().map(makePane)
        if panes.isEmpty { panes = [makePane(Panel(name: "Janela 1"))] }
        activePaneID = panes.first?.id
        save()
        updateBadge()
        cleanOrphanedStores()
        installKeyboardMonitor()
        configureMenuBarController()
    }

    private func makePane(_ panel: Panel) -> WebPane {
        let pane = WebPane(panel: panel)
        pane.onChange = { [weak self] in self?.save() }
        pane.onUnread = { [weak self, weak pane] in
            guard let pane else { return }
            self?.noteUnreadChange(for: pane)
        }
        return pane
    }

    func add() {
        var index = 1
        while panes.contains(where: { $0.panel.name == "Janela \(index)" }) { index += 1 }
        let average = panes.map(\.panel.weight).reduce(0, +) / Double(max(1, panes.count))
        let pane = makePane(Panel(name: "Janela \(index)", weight: max(0.1, average)))
        panes.append(pane)
        activePaneID = pane.id
        save()
    }

    func remove(_ pane: WebPane) {
        guard panes.count > 1 else { return }
        let id = pane.id
        pane.stop()
        panes.removeAll { $0.id == pane.id }
        if activePaneID == pane.id { activePaneID = panes.first?.id }
        unreadSnapshot.removeValue(forKey: id)
        if latestUnreadPaneID == id { latestUnreadPaneID = nil }
        save()
        updateBadge()
        Task { await removeWebsiteData(id) }
    }

    private func cleanOrphanedStores() {
        let active = Set(panes.map(\.id))
        Task {
            for identifier in await WKWebsiteDataStore.allDataStoreIdentifiers where !active.contains(identifier) {
                try? await WKWebsiteDataStore.remove(forIdentifier: identifier)
            }
        }
    }

    private func removeWebsiteData(_ id: UUID) async {
        // WebKit can finish releasing the store shortly after the view disappears.
        for _ in 0..<12 {
            do {
                try await WKWebsiteDataStore.remove(forIdentifier: id)
                return
            } catch {
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    private func noteUnreadChange(for pane: WebPane) {
        let previous = unreadSnapshot[pane.id] ?? 0
        if pane.unread > previous { latestUnreadPaneID = pane.id }
        unreadSnapshot[pane.id] = pane.unread
        updateBadge()
    }

    func activate(_ pane: WebPane) {
        activePaneID = pane.id
    }

    func attachMainWindow(_ window: NSWindow) {
        mainWindow = window
        if miniRailController == nil { miniRailController = MiniRailController(deck: self) }
        miniRailController?.attachMainWindow(window)
    }

    func presentMainWindow() {
        if let mainWindow {
            if mainWindow.isMiniaturized { mainWindow.deminiaturize(nil) }
            mainWindow.makeKeyAndOrderFront(nil)
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func setMenuBarEnabled(_ enabled: Bool) {
        menuBarEnabled = enabled
        defaults.set(enabled, forKey: menuBarEnabledKey)
        configureMenuBarController()
    }

    private func configureMenuBarController() {
        if menuBarEnabled {
            if menuBarController == nil { menuBarController = MenuBarController(deck: self) }
        } else {
            menuBarController = nil
        }
    }

    func setTheme(_ theme: AppTheme) {
        appTheme = theme
        defaults.set(theme.rawValue, forKey: themeKey)
    }

    func setLayoutMode(_ mode: DeckLayoutMode) {
        layoutMode = mode
        defaults.set(mode.rawValue, forKey: layoutModeKey)
    }

    func setRailWidth(_ width: Double) {
        railCollapsed = false
        railExpandedWidth = min(240, max(108, width))
        defaults.set(false, forKey: railCollapsedKey)
        defaults.set(railExpandedWidth, forKey: railWidthKey)
    }

    func setRailCollapsed(_ collapsed: Bool) {
        railCollapsed = collapsed
        defaults.set(collapsed, forKey: railCollapsedKey)
    }

    func toggleRailCollapsed() {
        setRailCollapsed(!railCollapsed)
    }

    func usesSingleColumn(width: Double) -> Bool {
        switch layoutMode {
        case .single:
            return true
        case .split:
            return false
        case .automatic:
            // Google Chat needs substantially more room than the draggable layout minimum.
            // Below roughly 620 px per account, a tabbed single column is more usable.
            return width < 620 * Double(max(1, panes.count))
        }
    }

    func selectPane(at index: Int) {
        guard panes.indices.contains(index) else { return }
        activePaneID = panes[index].id
    }

    func selectAdjacentPane(forward: Bool) {
        guard panes.count > 1, let current = panes.firstIndex(where: { $0.id == activePaneID }) else { return }
        let next = (current + (forward ? 1 : -1) + panes.count) % panes.count
        activePaneID = panes[next].id
    }

    private var activePane: WebPane? {
        panes.first { $0.id == activePaneID } ?? panes.first
    }

    func zoomActive(_ delta: Double) {
        guard let pane = activePane else { return }
        pane.zoom(pane.panel.zoom + delta)
    }

    func resetActiveZoom() {
        activePane?.zoom(1)
    }

    private func installKeyboardMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard flags.contains(.command) || flags.contains(.control) else { return event }
            if flags.contains(.control), event.keyCode == 48 {
                self.selectAdjacentPane(forward: !flags.contains(.shift))
                return nil
            }
            if let key = event.charactersIgnoringModifiers, let number = Int(key), (1...9).contains(number) {
                self.selectPane(at: number - 1)
                return nil
            }
            switch event.charactersIgnoringModifiers {
            case "=", "+":
                self.zoomActive(0.1)
                return nil
            case "-", "_":
                self.zoomActive(-0.1)
                return nil
            case "0":
                self.resetActiveZoom()
                return nil
            default:
                return event
            }
        }
    }

    func setWidths(_ widths: [Double], minimum: Double) {
        guard widths.count == panes.count else { return }
        objectWillChange.send()
        for (pane, width) in zip(panes, widths) {
            pane.panel.weight = max(0, width - minimum)
        }
        save()
    }

    func save() { storage.save(panes.map(\.panel)) }

    private func updateBadge() {
        NSApplication.shared.dockTile.badgeLabel = UnreadCount.dockLabel(panes.map(\.unread))
    }
}
