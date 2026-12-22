import AppKit
import SwiftUI
import Combine

@MainActor
final class MenuBarController: NSObject {
    private weak var deck: DeckModel?
    private var statusItem: NSStatusItem?
    private var cancellable: AnyCancellable?

    init(deck: DeckModel) {
        self.deck = deck
        super.init()
        DispatchQueue.main.async { [weak self] in
            Task { @MainActor in self?.install() }
        }
        cancellable = deck.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                Task { @MainActor in self?.updateSize() }
            }
        }
    }

    deinit {
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
    }

    private func install() {
        guard statusItem == nil, let deck else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let view = MenuBarStatusView(deck: deck)
        let hosting = NSHostingView(rootView: view)
        hosting.autoresizingMask = [.width, .height]

        if let button = item.button {
            button.image = nil
            button.title = ""
            button.addSubview(hosting)
            hosting.frame = button.bounds
        }
        statusItem = item
        updateSize()
    }

    private func updateSize() {
        guard let deck, let statusItem, let button = statusItem.button else { return }
        let width = 18 + Double(deck.panes.count) * 25 + 10 + 3 * 25
        guard statusItem.length != width else {
            button.subviews.first?.frame = button.bounds
            return
        }
        statusItem.length = width
        DispatchQueue.main.async { [weak button] in
            guard let button else { return }
            button.subviews.first?.frame = button.bounds
        }
    }
}

@MainActor
struct MenuBarStatusView: View {
    @ObservedObject var deck: DeckModel

    var body: some View {
        HStack(spacing: 4) {
            ForEach(deck.panes) { pane in
                MenuBarAccountButton(pane: pane) {
                    deck.activate(pane)
                    deck.presentMainWindow()
                }
            }

            Rectangle()
                .fill(Color.white.opacity(0.24))
                .frame(width: 1, height: 15)
                .padding(.horizontal, 2)

            MenuBarIconButton(systemName: "paintpalette.fill", helpText: "Tema da interface") {
                presentNativeMenu(items: AppTheme.allCases.map { theme in
                    NativeMenuItem(title: theme.title, isSelected: deck.appTheme == theme) {
                        deck.setTheme(theme)
                    }
                })
            }

            MenuBarIconButton(systemName: deck.layoutMode == .split ? "rectangle.split.2x1.fill" : "rectangle.fill", helpText: "Modo de layout") {
                presentNativeMenu(items: [
                    NativeMenuItem(title: "Automático responsivo", isSelected: deck.layoutMode == .automatic) {
                        deck.setLayoutMode(.automatic)
                    },
                    NativeMenuItem(title: "Uma coluna com abas", isSelected: deck.layoutMode == .single) {
                        deck.setLayoutMode(.single)
                    },
                    NativeMenuItem(title: "Colunas lado a lado", isSelected: deck.layoutMode == .split) {
                        deck.setLayoutMode(.split)
                    },
                ])
            }

            MenuBarIconButton(systemName: "plus", helpText: "Adicionar janela") {
                deck.add()
                deck.presentMainWindow()
            }
        }
        .padding(.horizontal, 5)
        .frame(height: 22)
    }
}

@MainActor
struct MenuBarAccountButton: View {
    @ObservedObject var pane: WebPane
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                PaneIconView(pane: pane, size: 18)
                if pane.unread > 0 {
                    Text(pane.unread > 9 ? "9+" : String(pane.unread))
                        .font(.system(size: 6.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(minWidth: 11, minHeight: 11)
                        .padding(.horizontal, 1)
                        .background(Color.red, in: Capsule())
                        .offset(x: 4, y: -3)
                }
            }
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(hovering ? 1.1 : 1)
        .brightness(hovering ? 0.08 : 0)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onHover { hovering = $0 }
        .help(pane.unread > 0 ? "\(pane.panel.name) — \(pane.unread) não lidas" : pane.panel.name)
    }
}

@MainActor
struct MenuBarIconButton: View {
    let systemName: String
    let helpText: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background(Color(white: 0.12, opacity: hovering ? 0.9 : 0.68), in: Circle())
        .scaleEffect(hovering ? 1.08 : 1)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onHover { hovering = $0 }
        .help(Text(helpText))
    }
}
