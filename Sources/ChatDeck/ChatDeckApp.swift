import AppKit
import SwiftUI
import ChatDeckCore

@main
@MainActor
struct ChatDeckApp: App {
    @StateObject private var model = BrowserModel()
    var body: some Scene {
        Window("ChatDeck", id: "main") {
            BrowserDeckView(model: model)
                .frame(minWidth: 510, minHeight: 390)
        }
        .defaultSize(width: 660, height: 520)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Novo painel") { model.add() }.keyboardShortcut("t", modifiers: .command)
            }
        }
    }
}

@MainActor
struct BrowserDeckView: View {
    @ObservedObject var model: BrowserModel
    @State private var editing: Panel?
    @State private var deleting: Panel?
    @State private var name = ""
    @State private var address = ""
    @State private var invalid = false
    @State private var opening = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Seus painéis").font(.title2.weight(.semibold))
                    Text("Sessões independentes no Google Chrome").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    opening = true
                    Task { await model.openAll(); opening = false }
                } label: { Label("Abrir todos", systemImage: "play.fill") }
                .buttonStyle(.borderedProminent)
                .disabled(opening)
                Button { model.arrange() } label: { Image(systemName: "rectangle.split.3x1") }
                    .help("Organizar janelas lado a lado")
                    .disabled(!model.accessibility || model.running.isEmpty)
            }
            if !model.accessibility {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "rectangle.split.3x1").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Organização automática e contador").font(.subheadline.weight(.medium))
                        Text("Opcional: conceda Acessibilidade para mover e dimensionar somente as janelas do ChatDeck e ler o título delas para contar não lidas. Sem isso, organize-as manualmente e o contador fica desligado.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Permitir") { model.requestAccessibility() }
                }.padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
            }
            if let error = model.error {
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                    Text(error).font(.caption)
                    Spacer()
                    Button("OK") { model.error = nil }
                }.padding(8).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            }
            if !model.pending.isEmpty {
                HStack {
                    Text("\(model.pending.count) perfil(is) aguardando exclusão").font(.caption)
                    Spacer()
                    Button("Tentar limpar") { Task { await model.retryCleanup() } }
                }
            }
            if let warning = model.legacyWarning {
                HStack {
                    Text(warning).font(.caption)
                    Spacer()
                    Button("Tentar limpar") { Task { await model.purgeLegacyData() } }
                }
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(model.panels) { panel in
                        HStack(spacing: 12) {
                            Image(systemName: "bubble.left.and.bubble.right.fill")
                                .font(.title2).foregroundStyle(.tint)
                                .frame(width: 32)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(panel.name).font(.headline).lineLimit(1)
                                Text(panel.url.host ?? "HTTPS").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let count = model.badges[panel.id], count > 0 {
                                Text(String(count)).font(.caption.weight(.semibold)).padding(.horizontal, 7).padding(.vertical, 3)
                                    .foregroundStyle(.white).background(.red, in: Capsule())
                            }
                            if model.busy.contains(panel.id) { ProgressView().controlSize(.small) }
                            else {
                                Button(model.running.contains(panel.id) ? "Mostrar" : "Abrir") {
                                    Task { await model.open(panel) }
                                }
                                Menu {
                                    Button("Editar nome e endereço…") {
                                        name = panel.name; address = panel.url.absoluteString; invalid = false; editing = panel
                                    }
                                    Divider()
                                    Button("Fechar e excluir perfil", role: .destructive) { deleting = panel }
                                } label: { Image(systemName: "ellipsis.circle") }
                                    .fixedSize().menuIndicator(.hidden)
                            }
                        }
                        .padding(12)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            Text("O Chrome mantém suas proteções e políticas. Use estes perfis somente se sua empresa permitir. O contador do Dock depende dos números expostos no título.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(18)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.add() } label: { Image(systemName: "plus") }.help("Adicionar painel (⌘T)")
            }
        }
        .sheet(item: $editing) { panel in
            VStack(alignment: .leading, spacing: 12) {
                Text("Editar painel").font(.title2.weight(.semibold))
                TextField("Nome", text: $name)
                TextField("Endereço HTTPS", text: $address)
                Text("O endereço é usado na próxima abertura do perfil. O ChatDeck não lê o histórico de navegação.")
                    .font(.caption).foregroundStyle(.secondary)
                if invalid { Text("Informe um endereço HTTPS válido.").foregroundStyle(.red).font(.caption) }
                HStack {
                    Spacer()
                    Button("Cancelar") { editing = nil }.keyboardShortcut(.cancelAction)
                    Button("Salvar") {
                        if model.update(id: panel.id, name: name, address: address) { editing = nil }
                        else { invalid = true }
                    }.keyboardShortcut(.defaultAction)
                }
            }.padding(24).frame(width: 430)
        }
        .alert("Fechar e excluir este perfil?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Cancelar", role: .cancel) { deleting = nil }
            Button("Excluir perfil", role: .destructive) {
                if let panel = deleting { Task { await model.remove(panel) } }
                deleting = nil
            }
        } message: {
            Text("O Chrome será encerrado normalmente para este perfil, e os dados locais dele serão excluídos. O Chrome principal e outras sessões não são alterados. Nenhum login remoto é revogado.")
        }
    }
}
