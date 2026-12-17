import SwiftUI
import AppKit
import WebKit
import ChatDeckCore

@main
@MainActor
struct ChatDeckApp: App {
    @StateObject private var deck = DeckModel()

    var body: some Scene {
        Window("ChatDeck", id: "main") {
            DeckView(deck: deck)
                .frame(minWidth: 480, minHeight: 360)
        }
        .defaultSize(width: 1320, height: 820)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Novo painel") { deck.add() }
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
    private let divider: Double = 8

    var body: some View {
        GeometryReader { geometry in
            let gaps = divider * Double(max(0, deck.panes.count - 1))
            let available = max(Double(geometry.size.width) - gaps, minimum * Double(deck.panes.count))
            let widths = DeckLayout.widths(weights: deck.panes.map { $0.panel.weight }, available: available, minimum: minimum)
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(deck.panes.enumerated()), id: \.element.id) { index, pane in
                        PaneView(pane: pane, close: { deck.remove(pane) })
                            .frame(width: CGFloat(widths[index]))
                            .frame(maxHeight: .infinity)
                        if index < deck.panes.count - 1 {
                            Rectangle()
                                .fill(Color(nsColor: .separatorColor))
                                .frame(width: 1)
                                .frame(width: CGFloat(divider))
                                .contentShape(Rectangle())
                                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                                    .onChanged { value in
                                        if dragWidths == nil { dragWidths = widths }
                                        guard let original = dragWidths else { return }
                                        let next = DeckLayout.resize(original, divider: index, delta: Double(value.translation.width), minimum: minimum)
                                        deck.setWidths(next, minimum: minimum)
                                    }
                                    .onEnded { _ in dragWidths = nil })
                                .accessibilityLabel("Redimensionar painéis")
                        }
                    }
                }
                .frame(height: geometry.size.height)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .safeAreaInset(edge: .top, spacing: 0) {
            if let warning = deck.cleanupWarning {
                HStack {
                    Label(warning, systemImage: "exclamationmark.triangle").font(.caption)
                    Spacer()
                    Button("Tentar novamente") { deck.retryCleanup() }
                }.padding(8).background(.quaternary)
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Text("\(deck.panes.count) \(deck.panes.count == 1 ? "painel" : "painéis")")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
            ToolbarItem(placement: .primaryAction) {
                Button { deck.add() } label: { Image(systemName: "plus") }
                    .help("Adicionar painel (⌘T)")
                    .accessibilityLabel("Adicionar painel")
            }
        }
    }
}

@MainActor
struct PaneView: View {
    @ObservedObject var pane: WebPane
    let close: () -> Void
    @State private var editing = false
    @State private var address = ""
    @State private var name = ""
    @State private var invalid = false
    @State private var confirmingClose = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .foregroundStyle(.tint)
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
                Button { pane.goBack() } label: { Image(systemName: "chevron.left") }
                    .help("Voltar")
                    .accessibilityLabel("Voltar")
                Button { pane.reload() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Recarregar")
                    .accessibilityLabel("Recarregar")
                Menu {
                    Button("Nome e endereço…") { beginEdit() }
                    Button("Abrir no navegador") { pane.openExternal() }
                    Divider()
                    Button("Diminuir zoom") { pane.zoom(pane.panel.zoom - 0.1) }
                    Button("Aumentar zoom") { pane.zoom(pane.panel.zoom + 0.1) }
                    Button("Compacto (85%)") { pane.zoom(0.85) }
                    Button("Tamanho normal (100%)") { pane.zoom(1) }
                    Divider()
                    Button("Fechar painel e limpar sessão", role: .destructive) { confirmingClose = true }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Opções do painel")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Button { beginEdit() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "lock.shield")
                    Text(pane.panel.url.host ?? "Endereço")
                        .lineLimit(1)
                    Spacer()
                    Text("\(Int((pane.panel.zoom * 100).rounded()))%")
                        .monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
            .help("Editar endereço")
            Divider()

            if let error = pane.error {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Não foi possível carregar a página", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text(error).font(.caption).foregroundStyle(.secondary)
                    Button("Tentar novamente") { pane.reload() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                Divider()
            }
            if pane.isNativeChat {
                GoogleAccountView(account: pane.chat)
            } else if pane.googleLoginBlocked {
                VStack(spacing: 12) {
                    Image(systemName: "lock.shield").font(.system(size: 32)).foregroundStyle(.secondary)
                    Text("Login do Google no navegador").font(.headline)
                    Text("O ChatDeck não recebe sua senha do Google. A autenticação incorporada está bloqueada por segurança. A sessão do navegador não é transferida para o painel.")
                        .font(.callout).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Button("Abrir Google Chat no navegador") { pane.openExternal() }
                        .buttonStyle(.borderedProminent)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let webView = pane.webView {
                WebSurface(webView: webView)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $editing) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Editar painel").font(.title2.bold())
                TextField("Nome", text: $name)
                TextField("Endereço", text: $address)
                if invalid { Text("Informe um endereço HTTPS válido.").foregroundStyle(.red).font(.caption) }
                HStack {
                    Spacer()
                    Button("Cancelar") { editing = false }.keyboardShortcut(.cancelAction)
                    Button("Salvar") {
                        guard let url = Panel.address(address) else { invalid = true; return }
                        pane.rename(name)
                        if url != pane.panel.url { pane.navigate(url) }
                        editing = false
                    }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(24)
            .frame(width: 440)
        }
        .alert("Fechar \(pane.panel.name)?", isPresented: $confirmingClose) {
            Button("Cancelar", role: .cancel) {}
            Button("Fechar", role: .destructive) { close() }
        } message: {
            Text("O painel será removido, e seu perfil WebKit e tokens do Keychain serão excluídos. Isso não encerra sessões no navegador externo.")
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
