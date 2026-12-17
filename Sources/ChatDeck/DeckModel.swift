import AppKit
import SwiftUI
import WebKit
import ChatDeckCore

@MainActor
final class DeckModel: ObservableObject {
    @Published private(set) var panes: [WebPane] = []
    @Published private(set) var cleanupWarning: String?
    private let storage = DeckStorage()
    private var cleanupTask: Task<Void, Never>?

    init() {
        panes = storage.load().map(makePane)
        save()
        cleanUnusedProfiles()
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
        guard panes.contains(where: { $0.id == pane.id }) else { return }
        pane.stop()
        panes.removeAll { $0.id == pane.id }
        if panes.isEmpty { add() }
        save()
        updateBadge()
        cleanUnusedProfiles()
    }

    // Named WebKit profiles belong to this app. Delete profiles not present in the
    // saved layout, including leftovers from older versions or interrupted deletion.
    // Reconcile again after launch so a crash cannot permanently orphan a session.
    private func cleanUnusedProfiles() {
        cleanupTask?.cancel()
        cleanupTask = Task { @MainActor [weak self] in
            for attempt in 0..<5 {
                if attempt > 0 { try? await Task.sleep(nanoseconds: UInt64(attempt) * 500_000_000) }
                guard !Task.isCancelled, let self else { return }
                let existing = await WKWebsiteDataStore.allDataStoreIdentifiers
                var failed = false
                do { try ChatKeychain.purgeOrphans(keep: Set(self.panes.map(\.id))) }
                catch { failed = true }
                for id in existing {
                    guard !Task.isCancelled else { return }
                    guard !self.panes.contains(where: { $0.id == id }) else { continue }
                    do { try await WKWebsiteDataStore.remove(forIdentifier: id) }
                    catch { failed = true }
                }
                guard !Task.isCancelled else { return }
                if !failed { self.cleanupWarning = nil; return }
                if attempt == 4 {
                    self.cleanupWarning = "Não foi possível excluir um perfil local ou token do Keychain. Tente novamente ou reinicie o ChatDeck."
                }
            }
        }
    }

    func retryCleanup() { cleanUnusedProfiles() }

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
