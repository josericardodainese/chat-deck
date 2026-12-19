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
    private let minimum: Double = 260
    private let divider: Double = 10

    var body: some View {
        GeometryReader { geometry in
            let count = deck.panes.count
            let gaps = divider * Double(max(0, count - 1))
            let contentWidth = max(Double(geometry.size.width), minimum * Double(count) + gaps)
            let available = max(0, contentWidth - gaps)
            let widths = DeckLayout.widths(weights: deck.panes.map(\.panel.weight), available: available, minimum: minimum)

            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(deck.panes.enumerated()), id: \.element.id) { index, pane in
                        PaneView(
                            pane: pane,
                            canClose: deck.panes.count > 1,
                            close: { deck.remove(pane) }
                        )
                        .frame(width: CGFloat(widths[index]))
                        .frame(maxHeight: .infinity)

                        if index < deck.panes.count - 1 {
                            Rectangle()
                                .fill(Color.clear)
                                .frame(width: CGFloat(divider))
                                .overlay {
                                    Rectangle()
                                        .fill(Color(nsColor: .separatorColor))
                                        .frame(width: 1)
                                }
                                .contentShape(Rectangle())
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
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Text("\(deck.panes.count) \(deck.panes.count == 1 ? "janela" : "janelas")")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
            ToolbarItem(placement: .primaryAction) {
                Button { deck.add() } label: { Image(systemName: "plus") }
                    .help("Adicionar janela (⌘T)")
                    .accessibilityLabel("Adicionar janela")
            }
        }
    }
}

@MainActor
struct PaneView: View {
    @ObservedObject var pane: WebPane
    let canClose: Bool
    let close: () -> Void
    @State private var editing = false
    @State private var confirmingClose = false
    @State private var name = ""
    @State private var address = ""
    @State private var invalid = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .foregroundStyle(.tint)
                    .font(.system(size: 12))
                Text(pane.panel.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if pane.unread > 0 {
                    Text(pane.unread > 999 ? "999+" : String(pane.unread))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.red, in: Capsule())
                        .accessibilityLabel("\(pane.unread) não lidas")
                }
                Spacer(minLength: 2)
                if pane.loading { ProgressView().controlSize(.mini) }
                Menu {
                    Button("Recarregar") { pane.reload() }
                    Button("Voltar") { pane.goBack() }
                        .disabled(!pane.canGoBack)
                    Button("Abrir página atual no navegador") {
                        NSWorkspace.shared.open(pane.currentURL ?? pane.panel.url)
                    }
                    Divider()
                    Button("Diminuir zoom") { pane.zoom(pane.panel.zoom - 0.1) }
                    Button("Aumentar zoom") { pane.zoom(pane.panel.zoom + 0.1) }
                    Button("Zoom 85%") { pane.zoom(0.85) }
                    Button("Zoom 100%") { pane.zoom(1) }
                    Divider()
                    Button("Nome e endereço…") { beginEdit() }
                    if canClose {
                        Divider()
                        Button("Remover janela e apagar sessão", role: .destructive) { confirmingClose = true }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 13))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Opções da janela")
            }
            .padding(.horizontal, 10)
            .frame(height: 32)

            Divider()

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
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $editing) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Editar janela").font(.title2.weight(.semibold))
                TextField("Nome", text: $name)
                TextField("Endereço HTTPS", text: $address)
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

    private func beginEdit() {
        name = pane.panel.name
        address = pane.panel.url.absoluteString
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
