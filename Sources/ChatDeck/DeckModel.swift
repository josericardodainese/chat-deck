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
        save()
    }

    private func makePane(_ panel: Panel) -> WebPane {
        let pane = WebPane(panel: panel)
        pane.onChange = { [weak self] in self?.save() }
        pane.onUnread = { [weak self] in self?.updateBadge() }
        return pane
    }

    func add() {
        var n = 1
        while panes.contains(where: { $0.panel.name == "Chat \(n)" }) { n += 1 }
        let average = panes.map { $0.panel.weight }.reduce(0, +) / Double(max(1, panes.count))
        panes.append(makePane(Panel(name: "Chat \(n)", weight: max(0.1, average))))
        save()
    }

    func remove(_ pane: WebPane) {
        guard panes.count > 1 else { return }
        let id = pane.id
        pane.stop()
        panes.removeAll { $0.id == pane.id }
        save()
        updateBadge()
        Task { await Self.removeSessionData(id) }
    }

    /// Deletes the panel's WebKit profile (cookies, login, cache). Retries while the web view is still being torn down.
    private static func removeSessionData(_ id: UUID) async {
        for attempt in 1...5 {
            do {
                try await WKWebsiteDataStore.remove(forIdentifier: id)
                return
            } catch {
                if attempt == 5 { NSLog("ChatDeck: could not remove session data for panel %@: %@", id.uuidString, error.localizedDescription) }
                try? await Task.sleep(for: .seconds(1))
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
