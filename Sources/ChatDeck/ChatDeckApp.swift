import AppKit
import SwiftUI
import WebKit
import ChatDeckCore

@main
@MainActor
struct ChatDeckApp: App {
    @StateObject private var deck = DeckModel()

    var body: some Scene {
        Window("ChatDeck", id: "main") {
            DeckView(deck: deck)
                .preferredColorScheme(.dark)
                .frame(minWidth: 420, minHeight: 360)
        }
        .defaultSize(width: 1320, height: 820)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nova janela") { deck.add() }
                    .keyboardShortcut("t", modifiers: .command)
            }
        }
    }
}

@MainActor
struct DeckView: View {
    @ObservedObject var deck: DeckModel
    @State private var dragWidths: [Double]?
    @State private var railDragWidth: Double?
    private let minimum: Double = 260
    private let divider: Double = 10

    var body: some View {
        GeometryReader { geometry in
            let railWidth = deck.railWidth
            let contentWidth = max(0, Double(geometry.size.width) - railWidth)
            HStack(spacing: 0) {
                if deck.usesSingleColumn(width: contentWidth) {
                    SingleColumnDeckView(deck: deck)
                        .frame(width: CGFloat(contentWidth), height: geometry.size.height)
                } else {
                    splitLayout(geometry: geometry, width: contentWidth)
                        .frame(width: CGFloat(contentWidth), height: geometry.size.height)
                }

                Rectangle()
                    .fill(Color.clear)
                    .frame(width: 12)
                    .overlay {
                        Capsule()
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 3, height: 38)
                    }
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .global)
                            .onChanged { value in
                                if railDragWidth == nil { railDragWidth = railWidth }
                                let width = (railDragWidth ?? railWidth) - Double(value.translation.width)
                                if width < 76 {
                                    deck.setRailCollapsed(true)
                                } else {
                                    deck.setRailWidth(width)
                                }
                            }
                            .onEnded { _ in railDragWidth = nil }
                    )
                    .accessibilityLabel("Arrastar barra lateral de contas")

                AccountRailView(deck: deck)
                    .frame(width: CGFloat(railWidth))
                    .frame(maxHeight: .infinity)
            }
        }
        .background(ChromePalette.canvas)
        .background(MainWindowAccessor { window in
            deck.attachMainWindow(window)
        })
        .toolbarBackground(ChromePalette.canvas, for: .windowToolbar)
        .toolbarBackground(.visible, for: .windowToolbar)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Text("\(deck.panes.count) \(deck.panes.count == 1 ? "janela" : "janelas")")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 15))
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Automático responsivo") { deck.setLayoutMode(.automatic) }
                        .symbolRenderingMode(.monochrome)
                    Button("Uma coluna com abas") { deck.setLayoutMode(.single) }
                    Button("Colunas lado a lado") { deck.setLayoutMode(.split) }
                } label: {
                    Image(systemName: deck.layoutMode == .split ? "rectangle.split.2x1" : "rectangle")
                }
                .help("Modo de layout")
                .accessibilityLabel("Modo de layout")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { deck.add() } label: { Image(systemName: "plus") }
                    .help("Adicionar janela (⌘T)")
                    .accessibilityLabel("Adicionar janela")
            }
        }
    }

    private func splitLayout(geometry: GeometryProxy, width availableWidth: Double) -> some View {
        let count = deck.panes.count
        let gaps = divider * Double(max(0, count - 1))
        let contentWidth = max(availableWidth, minimum * Double(count) + gaps)
        let available = max(0, contentWidth - gaps)
        let widths = DeckLayout.widths(weights: deck.panes.map(\.panel.weight), available: available, minimum: minimum)

        return ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(Array(deck.panes.enumerated()), id: \.element.id) { index, pane in
                    PaneView(
                        pane: pane,
                        canClose: deck.panes.count > 1,
                        close: { deck.remove(pane) },
                        activate: { deck.activate(pane) }
                    )
                    .frame(width: CGFloat(widths[index]))
                    .frame(maxHeight: .infinity)

                    if index < deck.panes.count - 1 {
                        Rectangle()
                            .fill(Color.clear)
                            .frame(width: CGFloat(divider))
                            .overlay {
                                Rectangle()
                                    .fill(Color.white.opacity(0.09))
                                    .frame(width: 1)
                            }
                            .contentShape(Rectangle())
                            .onHover { inside in
                                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                            }
                            .gesture(
                                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                                    .onChanged { value in
                                        if dragWidths == nil { dragWidths = widths }
                                        guard let original = dragWidths else { return }
                                        let next = DeckLayout.resize(
                                            original,
                                            divider: index,
                                            delta: Double(value.translation.width),
                                            minimum: minimum
                                        )
                                        deck.setWidths(next, minimum: minimum)
                                    }
                                    .onEnded { _ in dragWidths = nil }
                            )
                            .accessibilityLabel("Redimensionar painéis")
                    }
                }
            }
            .frame(width: CGFloat(contentWidth), height: geometry.size.height)
        }
    }
}

@MainActor
struct SingleColumnDeckView: View {
    @ObservedObject var deck: DeckModel

    private var selectedPane: WebPane? {
        deck.panes.first { $0.id == deck.activePaneID } ?? deck.panes.first
    }

    var body: some View {
        ZStack {
            ForEach(deck.panes) { pane in
                let selected = pane.id == selectedPane?.id
                PaneView(
                    pane: pane,
                    canClose: deck.panes.count > 1,
                    close: { deck.remove(pane) },
                    activate: { deck.activate(pane) }
                )
                .opacity(selected ? 1 : 0)
                .allowsHitTesting(selected)
                .accessibilityHidden(!selected)
                .zIndex(selected ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}


enum ChromePalette {
    static let canvas = Color(red: 0.055, green: 0.06, blue: 0.075)
    static let rail = Color(red: 0.075, green: 0.08, blue: 0.10)
    static let panel = Color(red: 0.105, green: 0.11, blue: 0.135)
    static let control = Color.white.opacity(0.075)
    static let controlStrong = Color.white.opacity(0.12)
    static let stroke = Color.white.opacity(0.075)
    static let accent = Color(red: 0.24, green: 0.74, blue: 0.57)
}

let accountTileColors: [Color] = [
    Color(red: 0.32, green: 0.55, blue: 0.95),
    Color(red: 0.55, green: 0.36, blue: 0.95),
    Color(red: 0.22, green: 0.72, blue: 0.56),
    Color(red: 0.95, green: 0.50, blue: 0.24),
    Color(red: 0.88, green: 0.30, blue: 0.48),
    Color(red: 0.20, green: 0.70, blue: 0.82)
]

let defaultPaneIcon = "bubble.left.and.bubble.right"

private let paneIconChoices = [
    "bubble.left.and.bubble.right",
    "person.crop.circle",
    "briefcase",
    "envelope",
    "star",
    "house",
    "bell",
    "square.grid.2x2"
]

@MainActor
struct AccountRailView: View {
    @ObservedObject var deck: DeckModel

    private var expanded: Bool { !deck.railCollapsed && deck.railExpandedWidth >= 96 }
    private var totalUnread: Int { deck.panes.map(\.unread).reduce(0, +) }

    var body: some View {
        VStack(spacing: 8) {
            if expanded {
                HStack(spacing: 7) {
                    Text("Contas")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if totalUnread > 0 {
                        Text(totalUnread > 99 ? "99+" : String(totalUnread))
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(minWidth: 22)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color(red: 0.92, green: 0.18, blue: 0.28), in: Capsule())
                    }
                }
                .padding(.horizontal, 5)
                .padding(.top, 2)
            }

            VStack(spacing: expanded ? 4 : 8) {
                ForEach(deck.panes) { pane in
                    AccountRailRow(
                        pane: pane,
                        selected: pane.id == deck.activePaneID,
                        expanded: expanded && pane.panel.showName,
                        action: { deck.activate(pane) }
                    )
                }
            }

            Button { deck.add() } label: {
                if expanded {
                    Label("Adicionar", systemImage: "plus")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 8)
                        .background(ChromePalette.control, in: RoundedRectangle(cornerRadius: 10))
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 40, height: 40)
                        .background(ChromePalette.control, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .buttonStyle(.plain)
            .help("Adicionar janela (⌘T)")
            .padding(.top, expanded ? 2 : 0)

            Spacer(minLength: 4)

            Button { deck.toggleRailCollapsed() } label: {
                Image(systemName: expanded ? "chevron.right.2" : "chevron.left.2")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: expanded ? 34 : 30, height: 28)
                    .background(ChromePalette.control, in: RoundedRectangle(cornerRadius: 8))
                    .frame(maxWidth: expanded ? .infinity : nil)
            }
            .buttonStyle(.plain)
            .help(expanded ? "Minimizar barra de contas" : "Expandir barra de contas")
        }
        .padding(.horizontal, expanded ? 9 : 7)
        .padding(.vertical, 10)
        .background(ChromePalette.rail)
    }
}

@MainActor
struct AccountRailRow: View {
    @ObservedObject var pane: WebPane
    let selected: Bool
    let expanded: Bool
    let action: () -> Void

    private var unreadText: String {
        pane.unread > 99 ? "99+" : String(pane.unread)
    }

    private var usesSiteIcon: Bool {
        pane.favicon != nil && pane.panel.icon == defaultPaneIcon
    }

    var body: some View {
        Button(action: action) {
            if expanded {
                HStack(spacing: 9) {
                    accountIcon(size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(pane.panel.name)
                            .font(.system(size: 16.5, weight: selected ? .semibold : .medium))
                            .lineLimit(1)
                        if pane.unread > 0 {
                            Text("\(pane.unread) não \(pane.unread == 1 ? "lida" : "lidas")")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white.opacity(0.62))
                                .lineLimit(1)
                        } else {
                            Text(pane.panel.url.host ?? "")
                                .font(.system(size: 12.5, weight: .regular))
                                .foregroundStyle(.white.opacity(0.30))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 5)
                    if pane.unread > 0 {
                        unreadBadge(size: 13, horizontalPadding: 7, verticalPadding: 3)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .background(rowBackground(cornerRadius: 10))
                .overlay(alignment: .trailing) { selectionIndicator(cornerRadius: 3) }
                .contentShape(RoundedRectangle(cornerRadius: 10))
            } else {
                ZStack(alignment: .topTrailing) {
                    accountIcon(size: 40)
                        .padding(5)
                        .background(rowBackground(cornerRadius: 12))
                        .overlay(alignment: .trailing) { selectionIndicator(cornerRadius: 3) }

                    if pane.unread > 0 {
                        unreadBadge(size: 12, horizontalPadding: 5, verticalPadding: 2)
                            .offset(x: 6, y: -5)
                    }
                }
                .frame(width: 54, height: 54)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .help(pane.unread > 0 ? "\(pane.panel.name) — \(pane.unread) não lidas" : pane.panel.name)
        .accessibilityLabel("Abrir \(pane.panel.name)")
    }

    private func unreadBadge(size: Double, horizontalPadding: Double, verticalPadding: Double) -> some View {
        Text(unreadText)
            .font(.system(size: size, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(minWidth: size == 12 ? 21 : 24)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background(Color(red: 0.92, green: 0.18, blue: 0.28), in: Capsule())
            .overlay {
                Capsule().stroke(ChromePalette.rail, lineWidth: 1.5)
            }
    }

    private func rowBackground(cornerRadius: Double) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(selected ? ChromePalette.accent.opacity(0.18) : Color.white.opacity(selected ? 0.09 : 0.045))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(selected ? ChromePalette.accent.opacity(0.38) : Color.white.opacity(0.045), lineWidth: 1)
            }
    }

    private func selectionIndicator(cornerRadius: Double) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(selected ? ChromePalette.accent : Color.clear)
            .frame(width: 3)
            .padding(.vertical, 8)
            .padding(.trailing, 1)
    }

    private var tileColor: Color {
        let hash = pane.panel.id.uuidString.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return accountTileColors[hash % accountTileColors.count]
    }

    private func accountIcon(size: Double) -> some View {
        ZStack {
            if usesSiteIcon {
                RoundedRectangle(cornerRadius: size * 0.3)
                    .fill(Color.white.opacity(0.94))
            } else {
                RoundedRectangle(cornerRadius: size * 0.3)
                    .fill(
                        LinearGradient(
                            colors: [tileColor.opacity(0.92), tileColor.opacity(0.68)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            if usesSiteIcon, let favicon = pane.favicon {
                Image(nsImage: favicon)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .aspectRatio(contentMode: .fit)
                    .padding(size * 0.16)
            } else {
                Image(systemName: pane.panel.icon)
                    .font(.system(size: size * 0.43, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.3))
        .overlay {
            RoundedRectangle(cornerRadius: size * 0.3)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.20), radius: 3, x: 0, y: 1)
    }

}


@MainActor
struct PaneView: View {
    @ObservedObject var pane: WebPane
    let canClose: Bool
    let close: () -> Void
    let activate: () -> Void
    @State private var editing = false
    @State private var confirmingClose = false
    @State private var name = ""
    @State private var address = ""
    @State private var icon = "bubble.left.and.bubble.right"
    @State private var showName = true
    @State private var invalid = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                if pane.panel.icon == defaultPaneIcon, let favicon = pane.favicon {
                    Image(nsImage: favicon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 14, height: 14)
                } else {
                    Image(systemName: pane.panel.icon)
                        .foregroundStyle(.tint)
                        .font(.system(size: 12))
                }
                Text(pane.panel.name)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                if pane.unread > 0 {
                    Text(pane.unread > 999 ? "999+" : String(pane.unread))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(minWidth: 20)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.red, in: Capsule())
                        .accessibilityLabel("\(pane.unread) não lidas")
                }
                Spacer(minLength: 2)
                if pane.loading { ProgressView().controlSize(.mini) }
                HStack(spacing: 4) {
                    Button { pane.zoom(pane.panel.zoom - 0.1) } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 21, height: 21)
                    }
                    .buttonStyle(.plain)
                    .help("Diminuir zoom (Ctrl/⌘ −)")
                    Text("\(Int((pane.panel.zoom * 100).rounded()))%")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 50)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Button { pane.zoom(pane.panel.zoom + 0.1) } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 21, height: 21)
                    }
                    .buttonStyle(.plain)
                    .help("Aumentar zoom (Ctrl/⌘ +)")
                }
                .padding(.horizontal, 3)
                .padding(.vertical, 2)
                .background(ChromePalette.controlStrong, in: Capsule())
                Menu {
                    Button(pane.panel.zen ? "Desativar modo Zen" : "Ativar modo Zen") {
                        pane.setZen(!pane.panel.zen)
                    }
                    Divider()
                    Button(pane.panel.showName ? "Ocultar nome na barra" : "Mostrar nome na barra") {
                        pane.setAppearance(icon: pane.panel.icon, showName: !pane.panel.showName)
                    }
                    Divider()
                    Button("Aumentar zoom") { pane.zoom(pane.panel.zoom + 0.1) }
                    Button("Diminuir zoom") { pane.zoom(pane.panel.zoom - 0.1) }
                    Button("Zoom 85%") { pane.zoom(0.85) }
                    Button("Zoom 100%") { pane.zoom(1) }
                    Divider()
                    Button("Recarregar") { pane.reload() }
                    Button("Voltar") { pane.goBack() }
                        .disabled(!pane.canGoBack)
                    Button("Abrir página atual no navegador") {
                        NSWorkspace.shared.open(pane.currentURL ?? pane.panel.url)
                    }
                    Divider()
                    Button("Nome, ícone e endereço…") { beginEdit() }
                    if canClose {
                        Divider()
                        Button("Remover janela e apagar sessão", role: .destructive) { confirmingClose = true }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 24, height: 24)
                        .background(ChromePalette.controlStrong, in: RoundedRectangle(cornerRadius: 7))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Opções da janela")
            }
            .padding(.horizontal, 11)
            .frame(height: 37)
            .background(ChromePalette.panel)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.white.opacity(0.07))
                    .frame(height: 1)
            }

            if let error = pane.error {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption)
                        .lineLimit(2)
                    Spacer()
                    Button("Tentar novamente") { pane.reload() }
                        .controlSize(.small)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.quaternary)
                Divider()
            }

            WebSurface(webView: pane.webView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(ChromePalette.panel.opacity(0.42))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.075), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.24), radius: 8, x: 0, y: 2)
        .padding(3)
        .onHover { inside in
            if inside { activate() }
        }
        .sheet(isPresented: $editing) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Editar janela").font(.title2.weight(.semibold))
                TextField("Nome", text: $name)
                TextField("Endereço HTTPS", text: $address)
                Picker("Ícone da aba", selection: $icon) {
                    ForEach(paneIconChoices, id: \.self) { choice in
                        Label(choiceLabel(choice), systemImage: choice).tag(choice)
                    }
                }
                Toggle("Mostrar nome ao lado do ícone", isOn: $showName)
                Text("A página é recarregada dentro deste painel; nenhuma janela separada será aberta.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if invalid {
                    Text("Informe um endereço HTTPS válido.")
                        .foregroundStyle(.red)
                        .font(.caption)
                }
                HStack {
                    Spacer()
                    Button("Cancelar") { editing = false }
                        .keyboardShortcut(.cancelAction)
                    Button("Salvar") {
                        guard let url = Panel.address(address) else {
                            invalid = true
                            return
                        }
                        pane.rename(name)
                        pane.setAppearance(icon: icon, showName: showName)
                        pane.navigate(url)
                        editing = false
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(24)
            .frame(width: 430)
        }
        .alert("Remover \(pane.panel.name)?", isPresented: $confirmingClose) {
            Button("Cancelar", role: .cancel) {}
            Button("Remover e apagar sessão", role: .destructive) { close() }
        } message: {
            Text("A janela será removida do painel e os dados locais da sessão incorporada serão apagados. Isso não revoga sessões remotas nem altera outros navegadores.")
        }
    }

    private func choiceLabel(_ symbol: String) -> String {
        switch symbol {
        case "bubble.left.and.bubble.right": return "Chat"
        case "person.crop.circle": return "Pessoal"
        case "briefcase": return "Trabalho"
        case "envelope": return "E-mail"
        case "star": return "Favorito"
        case "house": return "Casa"
        case "bell": return "Alertas"
        case "square.grid.2x2": return "Espaços"
        default: return symbol
        }
    }

    private func beginEdit() {
        name = pane.panel.name
        address = pane.panel.url.absoluteString
        icon = pane.panel.icon
        showName = pane.panel.showName
        invalid = false
        editing = true
    }
}

@MainActor
struct WebSurface: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
