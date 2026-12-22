import AppKit
import SwiftUI
import WebKit
import UniformTypeIdentifiers
import ChatDeckCore

@main
@MainActor
struct ChatDeckApp: App {
    @StateObject private var deck = DeckModel()

    var body: some Scene {
        Window("ChatDeck", id: "main") {
            DeckView(deck: deck)
                .preferredColorScheme(deck.appTheme.preferredColorScheme)
                .environment(\.chatDeckPalette, deck.appTheme.palette)
                .frame(minWidth: 420, minHeight: 360)
        }
        .defaultSize(width: 1320, height: 820)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nova janela") { deck.add() }
                    .keyboardShortcut("t", modifiers: .command)
            }
            CommandMenu("ChatDeck") {
                Toggle("Ícones na barra do macOS", isOn: Binding(
                    get: { deck.menuBarEnabled },
                    set: { deck.setMenuBarEnabled($0) }
                ))
            }
        }
    }
}

@MainActor
struct DividerDragGrip: View {
    @Environment(\.chatDeckPalette) private var palette

    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(palette.controlStrong)
            .frame(width: 16, height: 16)
            .overlay {
                VStack(spacing: 2) {
                    HStack(spacing: 2) {
                        gripDot
                        gripDot
                    }
                    HStack(spacing: 2) {
                        gripDot
                        gripDot
                    }
                }
            }
            .shadow(color: Color.black.opacity(0.14), radius: 2, x: 0, y: 1)
            .allowsHitTesting(false)
    }

    private var gripDot: some View {
        Circle()
            .fill(palette.secondaryText)
            .frame(width: 2, height: 2)
    }
}

@MainActor
struct DeckView: View {
    @ObservedObject var deck: DeckModel
    @Environment(\.chatDeckPalette) private var palette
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
                    .frame(width: 8)
                    .overlay {
                        DividerDragGrip()
                    }
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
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
        .background(
            LinearGradient(
                colors: [palette.canvas, palette.canvasEnd],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .background(MainWindowAccessor { window in
            deck.attachMainWindow(window)
        })
        .toolbarBackground(palette.canvas, for: .windowToolbar)
        .toolbarBackground(.visible, for: .windowToolbar)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Text("\(deck.panes.count) \(deck.panes.count == 1 ? "janela" : "janelas")")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 15))
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ForEach(AppTheme.allCases) { theme in
                        Button {
                            deck.setTheme(theme)
                        } label: {
                            Label(theme.title, systemImage: deck.appTheme == theme ? "checkmark.circle.fill" : "circle")
                        }
                    }
                } label: {
                    Image(systemName: "paintpalette")
                }
                .help("Tema da interface")
                .accessibilityLabel("Tema da interface")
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
                                    .fill(Color.clear)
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


let accountTileColors: [Color] = [
    Color(hex: 0x2E7085),
    Color(hex: 0x5A6B44),
    Color(hex: 0xC85A3E),
    Color(hex: 0xC9954A),
    Color(hex: 0x7A8B67),
    Color(hex: 0x76543F)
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
    @Environment(\.chatDeckPalette) private var palette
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
                            .background(palette.badge, in: Capsule())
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
                        .background(palette.control, in: RoundedRectangle(cornerRadius: 10))
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 40, height: 40)
                        .background(palette.control, in: RoundedRectangle(cornerRadius: 12))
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
                    .background(palette.control, in: RoundedRectangle(cornerRadius: 8))
                    .frame(maxWidth: expanded ? .infinity : nil)
            }
            .buttonStyle(.plain)
            .help(expanded ? "Minimizar barra de contas" : "Expandir barra de contas")
        }
        .padding(.horizontal, expanded ? 7 : 7)
        .padding(.vertical, 10)
        .background(palette.rail)
    }
}

@MainActor
struct AccountRailRow: View {
    @Environment(\.chatDeckPalette) private var palette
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
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                        } else {
                            Text(pane.panel.url.host ?? "")
                                .font(.system(size: 12.5, weight: .regular))
                                .foregroundStyle(palette.tertiaryText)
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
                .background(rowBackground(cornerRadius: 12))
                .overlay(alignment: .trailing) { selectionIndicator(cornerRadius: 3) }
                .contentShape(RoundedRectangle(cornerRadius: 12))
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
            .background(palette.badge, in: Capsule())
            .overlay {
                Capsule().stroke(palette.rail, lineWidth: 1.5)
            }
    }

    private func rowBackground(cornerRadius: Double) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(selected ? palette.accent.opacity(0.18) : palette.primaryText.opacity(selected ? 0.09 : 0.045))
    }

    private func selectionIndicator(cornerRadius: Double) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(selected ? palette.accent : Color.clear)
            .frame(width: 3)
            .padding(.vertical, 8)
            .padding(.trailing, 1)
    }

    private func accountIcon(size: Double) -> some View {
        PaneIconView(pane: pane, size: size)
    }

}


@MainActor
struct PaneView: View {
    @Environment(\.chatDeckPalette) private var palette
    @ObservedObject var pane: WebPane
    let canClose: Bool
    let close: () -> Void
    let activate: () -> Void
    @State private var editing = false
    @State private var confirmingClose = false
    @State private var name = ""
    @State private var address = ""
    @State private var icon = "bubble.left.and.bubble.right"
    @State private var iconImage: Data?
    @State private var showName = true
    @State private var invalid = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                PaneIconView(pane: pane, size: 17, cornerRadius: 5)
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
                        .background(palette.badge, in: Capsule())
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
                .background(palette.controlStrong, in: Capsule())
                Menu {
                    Button(pane.panel.zen ? "Desativar modo Zen" : "Ativar modo Zen") {
                        pane.setZen(!pane.panel.zen)
                    }
                    Divider()
                    Button(pane.panel.showName ? "Ocultar nome na barra" : "Mostrar nome na barra") {
                        pane.setAppearance(icon: pane.panel.icon, showName: !pane.panel.showName, iconImage: pane.panel.iconImage)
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
                        .background(palette.controlStrong, in: RoundedRectangle(cornerRadius: 7))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Opções da janela")
            }
            .padding(.horizontal, 11)
            .frame(height: 37)
            .background(palette.panel)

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
        .background(palette.panel.opacity(0.42))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .shadow(color: Color.black.opacity(0.28), radius: 14, x: 0, y: 5)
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
                VStack(alignment: .leading, spacing: 8) {
                    Text("Imagem personalizada")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        if let iconImage, let image = NSImage(data: iconImage) {
                            Image(nsImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 42, height: 42)
                                .clipShape(RoundedRectangle(cornerRadius: 11))
                        } else {
                            RoundedRectangle(cornerRadius: 11)
                                .fill(palette.control)
                                .frame(width: 42, height: 42)
                                .overlay {
                                    Image(systemName: "photo")
                                        .foregroundStyle(.secondary)
                                }
                        }
                        Button("Escolher imagem…") { chooseIconImage() }
                        if iconImage != nil {
                            Button("Remover") { iconImage = nil }
                        }
                    }
                    Text("A imagem substitui o símbolo e o favicon nesta aba. Ela é redimensionada localmente para um ícone pequeno.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
                        pane.setAppearance(icon: icon, showName: showName, iconImage: iconImage)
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


    private func chooseIconImage() {
        let openPanel = NSOpenPanel()
        openPanel.title = "Escolher imagem do ícone"
        openPanel.allowedContentTypes = [.image]
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = false
        openPanel.canChooseFiles = true
        guard openPanel.runModal() == .OK,
              let url = openPanel.url,
              let image = NSImage(contentsOf: url),
              let data = normalizedIconImageData(image) else { return }
        iconImage = data
    }

    private func normalizedIconImageData(_ image: NSImage) -> Data? {
        let side = 128
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: side,
            pixelsHigh: side,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            NSGraphicsContext.restoreGraphicsState()
            return nil
        }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        NSColor.clear.setFill()
        NSRect(x: 0, y: 0, width: side, height: side).fill()

        let sourceSize = image.size
        if sourceSize.width > 0, sourceSize.height > 0 {
            let scale = min(CGFloat(side) / sourceSize.width, CGFloat(side) / sourceSize.height)
            let target = NSRect(
                x: (CGFloat(side) - sourceSize.width * scale) / 2,
                y: (CGFloat(side) - sourceSize.height * scale) / 2,
                width: sourceSize.width * scale,
                height: sourceSize.height * scale
            )
            image.draw(
                in: target,
                from: NSRect(origin: .zero, size: sourceSize),
                operation: .sourceOver,
                fraction: 1
            )
        }
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:])
    }

    private func beginEdit() {
        name = pane.panel.name
        address = pane.panel.url.absoluteString
        icon = pane.panel.icon
        iconImage = pane.panel.iconImage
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
