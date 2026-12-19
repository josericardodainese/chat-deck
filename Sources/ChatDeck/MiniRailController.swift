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
        let width = min(430, 71 + Double(deck.panes.count) * 50)
        return CGSize(width: width, height: 56)
    }
}

@MainActor
struct MiniRailView: View {
    @ObservedObject var deck: DeckModel
    @ObservedObject var controller: MiniRailController

    private var totalUnread: Int { deck.panes.map(\.unread).reduce(0, +) }

    var body: some View {
        HStack(spacing: 8) {
            if controller.collapsed {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ChromePalette.accent)
                        .frame(width: 34, height: 34)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    if totalUnread > 0 {
                        MiniUnreadBadge(count: totalUnread)
                            .offset(x: 6, y: -5)
                    }
                }
                .frame(width: 42, height: 40)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(deck.panes) { pane in
                            MiniAccountButton(pane: pane) {
                                deck.activate(pane)
                                controller.restoreMainWindow()
                            }
                        }
                    }
                    .padding(.horizontal, 1)
                }

                Rectangle()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: 1, height: 30)
            }

            Button { controller.toggleCollapsed() } label: {
                Image(systemName: controller.collapsed ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(width: 24, height: 30)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .help(controller.collapsed ? "Expandir mini-barra" : "Minimizar mini-barra")

            HStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { _ in
                    Capsule()
                        .fill(Color.white.opacity(0.34))
                        .frame(width: 2, height: 14)
                }
            }
            .frame(width: 10, height: 30)
            .contentShape(Rectangle())
            .accessibilityLabel("Arrastar mini-barra")
        }
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ChromePalette.rail.opacity(0.94), in: Capsule())
        .shadow(color: Color.black.opacity(0.34), radius: 14, x: 0, y: 5)
    }
}

@MainActor
struct MiniAccountButton: View {
    @ObservedObject var pane: WebPane
    let action: () -> Void

    private var usesSiteIcon: Bool {
        pane.favicon != nil && pane.panel.icon == defaultPaneIcon
    }

    private var tileColor: Color {
        let hash = pane.panel.id.uuidString.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return accountTileColors[hash % accountTileColors.count]
    }

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    if usesSiteIcon {
                        RoundedRectangle(cornerRadius: 11)
                            .fill(Color.white.opacity(0.94))
                    } else {
                        RoundedRectangle(cornerRadius: 11)
                            .fill(
                                LinearGradient(
                                    colors: [tileColor.opacity(0.94), tileColor.opacity(0.68)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }

                    if usesSiteIcon, let favicon = pane.favicon {
                        Image(nsImage: favicon)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .padding(5)
                    } else {
                        Image(systemName: pane.panel.icon)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 11))
                .overlay {
                    RoundedRectangle(cornerRadius: 11)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                }

                if pane.unread > 0 {
                    MiniUnreadBadge(count: pane.unread)
                        .offset(x: 6, y: -5)
                }
            }
            .frame(width: 42, height: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(pane.unread > 0 ? "\(pane.panel.name) — \(pane.unread) não lidas" : pane.panel.name)
    }
}

struct MiniUnreadBadge: View {
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : String(count))
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(minWidth: 19)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Color(red: 0.92, green: 0.18, blue: 0.28), in: Capsule())
            .overlay {
                Capsule().stroke(ChromePalette.rail, lineWidth: 1.5)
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
