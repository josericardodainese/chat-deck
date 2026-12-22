import AppKit
import SwiftUI

@MainActor
final class MiniRailPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class MiniRailController: NSObject, ObservableObject {
    @Published private(set) var collapsed: Bool
    private weak var deck: DeckModel?
    private weak var mainWindow: NSWindow?
    private var panel: MiniRailPanel?
    private var windowObservers: [NSObjectProtocol] = []
    private var appObservers: [NSObjectProtocol] = []
    private var panelObservers: [NSObjectProtocol] = []
    private let collapsedKey = "chatdeck.miniRail.collapsed.v1"
    private let originKey = "chatdeck.miniRail.origin.v1"

    init(deck: DeckModel) {
        self.deck = deck
        collapsed = UserDefaults.standard.bool(forKey: collapsedKey)
        super.init()
    }

    func attachMainWindow(_ window: NSWindow) {
        guard mainWindow !== window else { return }
        windowObservers.forEach { NotificationCenter.default.removeObserver($0) }
        windowObservers.removeAll()
        appObservers.forEach { NotificationCenter.default.removeObserver($0) }
        appObservers.removeAll()
        mainWindow = window

        let center = NotificationCenter.default
        windowObservers.append(center.addObserver(forName: NSWindow.didMiniaturizeNotification, object: window, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.updateVisibility() }
        })
        windowObservers.append(center.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: window, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.updateVisibility() }
        })
        windowObservers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.hide() }
        })
        appObservers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: NSApplication.shared, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.updateVisibility() }
        })
        appObservers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: NSApplication.shared, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.updateVisibility() }
        })

        updateVisibility()
    }

    func toggleCollapsed() {
        collapsed.toggle()
        UserDefaults.standard.set(collapsed, forKey: collapsedKey)
        resizePanel()
    }

    func restoreMainWindow() {
        guard let mainWindow else { return }
        if mainWindow.isMiniaturized { mainWindow.deminiaturize(nil) }
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func updateVisibility() {
        guard let mainWindow else { return }
        if mainWindow.isMiniaturized || !NSApplication.shared.isActive {
            show()
        } else {
            hide()
        }
    }

    private func show() {
        guard let deck else { return }
        if panel == nil { makePanel(deck: deck) }
        resizePanel()
        panel?.orderFrontRegardless()
    }

    private func hide() {
        panel?.orderOut(nil)
    }

    private func makePanel(deck: DeckModel) {
        let view = MiniRailView(deck: deck, controller: self)
        let hosting = NSHostingView(rootView: view)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        let panel = MiniRailPanel(
            contentRect: NSRect(origin: .zero, size: CGSize(width: 260, height: 56)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = hosting
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.animationBehavior = .utilityWindow
        panel.isReleasedWhenClosed = false
        self.panel = panel
        resizePanel(positionInitially: true)

        panelObservers.append(NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] note in
            guard let window = note.object as? NSWindow else { return }
            UserDefaults.standard.set([Double(window.frame.origin.x), Double(window.frame.origin.y)], forKey: self?.originKey ?? "chatdeck.miniRail.origin.v1")
        })
    }

    private func resizePanel(positionInitially: Bool = false) {
        guard let panel else { return }
        let size = contentSize()
        var origin = panel.frame.origin

        if positionInitially {
            if let saved = UserDefaults.standard.array(forKey: originKey) as? [Double], saved.count == 2 {
                origin = CGPoint(x: saved[0], y: saved[1])
            } else if let screen = NSScreen.main {
                let visible = screen.visibleFrame
                origin = CGPoint(
                    x: visible.midX - size.width / 2,
                    y: visible.minY + 30
                )
            }
        }

        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func contentSize() -> CGSize {
        guard let deck else { return CGSize(width: 116, height: 56) }
        if collapsed { return CGSize(width: 110, height: 56) }
        let width = min(560, 215 + Double(deck.panes.count) * 50)
        return CGSize(width: width, height: 56)
    }
}

@MainActor
struct MiniRailView: View {
    @ObservedObject var deck: DeckModel
    @ObservedObject var controller: MiniRailController

    private var palette: ThemePalette { deck.appTheme.palette }
    private var totalUnread: Int { deck.panes.map(\.unread).reduce(0, +) }

    var body: some View {
        HStack(spacing: 8) {
            if controller.collapsed {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .frame(width: 34, height: 34)
                        .background(palette.control, in: Circle())
                    if totalUnread > 0 {
                        MiniUnreadBadge(count: totalUnread, palette: palette)
                            .offset(x: 6, y: -5)
                    }
                }
                .frame(width: 42, height: 40)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(deck.panes) { pane in
                            MiniAccountButton(pane: pane, palette: palette) {
                                deck.activate(pane)
                                controller.restoreMainWindow()
                            }
                        }
                    }
                    .padding(.horizontal, 1)
                }

                MiniMenuButton(
                    systemName: "paintpalette.fill",
                    palette: palette,
                    helpText: "Tema da interface",
                    items: AppTheme.allCases.map { theme in
                        NativeMenuItem(title: theme.title, isSelected: deck.appTheme == theme) {
                            deck.setTheme(theme)
                        }
                    }
                )

                MiniMenuButton(
                    systemName: deck.layoutMode == .split ? "rectangle.split.2x1.fill" : "rectangle.fill",
                    palette: palette,
                    helpText: "Modo de layout",
                    items: [
                        NativeMenuItem(title: "Automático responsivo", isSelected: deck.layoutMode == .automatic) {
                            deck.setLayoutMode(.automatic)
                        },
                        NativeMenuItem(title: "Uma coluna com abas", isSelected: deck.layoutMode == .single) {
                            deck.setLayoutMode(.single)
                        },
                        NativeMenuItem(title: "Colunas lado a lado", isSelected: deck.layoutMode == .split) {
                            deck.setLayoutMode(.split)
                        },
                    ]
                )

                MiniActionButton(systemName: "plus", palette: palette, helpText: "Adicionar janela") {
                    deck.add()
                    controller.restoreMainWindow()
                }

                Rectangle()
                    .fill(palette.stroke)
                    .frame(width: 1, height: 30)
            }

            MiniActionButton(systemName: controller.collapsed ? "chevron.up" : "chevron.down", palette: palette, helpText: controller.collapsed ? "Expandir mini-barra" : "Minimizar mini-barra") {
                controller.toggleCollapsed()
            }

            HStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { _ in
                    Capsule()
                        .fill(palette.tertiaryText)
                        .frame(width: 2, height: 14)
                }
            }
            .frame(width: 10, height: 30)
            .contentShape(Rectangle())
            .accessibilityLabel("Arrastar mini-barra")
        }
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.rail.opacity(0.94), in: Capsule())
        .shadow(color: Color.black.opacity(0.34), radius: 14, x: 0, y: 5)
    }
}

@MainActor
struct MiniActionButton: View {
    let systemName: String
    let palette: ThemePalette
    let helpText: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(palette.primaryText)
                .frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
        .background(hovering ? palette.controlStrong : palette.control, in: Circle())
        .scaleEffect(hovering ? 1.08 : 1)
        .brightness(hovering ? 0.06 : 0)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onHover { hovering = $0 }
        .help(Text(helpText))
    }
}

@MainActor
struct MiniMenuButton: View {
    let systemName: String
    let palette: ThemePalette
    let helpText: String
    let items: [NativeMenuItem]
    @State private var hovering = false

    var body: some View {
        Button {
            presentMenu()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(palette.primaryText)
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background(hovering ? palette.controlStrong : palette.control, in: Circle())
        .scaleEffect(hovering ? 1.08 : 1)
        .brightness(hovering ? 0.06 : 0)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onHover { hovering = $0 }
        .help(Text(helpText))
    }

    private func presentMenu() {
        presentNativeMenu(items: items)
    }
}

@MainActor
struct MiniAccountButton: View {
    @ObservedObject var pane: WebPane
    let palette: ThemePalette
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                PaneIconView(pane: pane, size: 36)

                if pane.unread > 0 {
                    MiniUnreadBadge(count: pane.unread, palette: palette)
                        .offset(x: 6, y: -5)
                }
            }
            .frame(width: 42, height: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(hovering ? 1.09 : 1)
        .brightness(hovering ? 0.08 : 0)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onHover { hovering = $0 }
        .help(pane.unread > 0 ? "\(pane.panel.name) — \(pane.unread) não lidas" : pane.panel.name)
    }
}

struct MiniUnreadBadge: View {
    let count: Int
    let palette: ThemePalette

    var body: some View {
        Text(count > 99 ? "99+" : String(count))
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(minWidth: 19)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(palette.badge, in: Capsule())
            .overlay {
                Capsule().stroke(palette.rail, lineWidth: 1.5)
            }
    }
}

@MainActor
struct MainWindowAccessor: NSViewRepresentable {
    let resolve: @MainActor (NSWindow) -> Void

    func makeNSView(context: Context) -> WindowResolverView {
        let view = WindowResolverView()
        view.resolve = resolve
        return view
    }

    func updateNSView(_ view: WindowResolverView, context: Context) {
        view.resolve = resolve
    }
}

final class WindowResolverView: NSView {
    var resolve: (@MainActor (NSWindow) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        Task { @MainActor in
            self.resolve?(window)
        }
    }
}
