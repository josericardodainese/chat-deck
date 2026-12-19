import AppKit
import SwiftUI
import WebKit
import ChatDeckCore

@MainActor
final class DeckModel: ObservableObject {
    @Published private(set) var panes: [WebPane] = []
    private let storage = DeckStorage()

    init() {
        panes = storage.load().map(makePane)
        if panes.isEmpty { panes = [makePane(Panel(name: "Janela 1"))] }
        save()
        updateBadge()
        cleanOrphanedStores()
    }

    private func makePane(_ panel: Panel) -> WebPane {
        let pane = WebPane(panel: panel)
        pane.onChange = { [weak self] in self?.save() }
        pane.onUnread = { [weak self] in self?.updateBadge() }
        return pane
    }

    func add() {
        var index = 1
        while panes.contains(where: { $0.panel.name == "Janela \(index)" }) { index += 1 }
        let average = panes.map(\.panel.weight).reduce(0, +) / Double(max(1, panes.count))
        panes.append(makePane(Panel(name: "Janela \(index)", weight: max(0.1, average))))
        save()
    }

    func remove(_ pane: WebPane) {
        guard panes.count > 1 else { return }
        let id = pane.id
        pane.stop()
        panes.removeAll { $0.id == pane.id }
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
