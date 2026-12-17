import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct GoogleAccountView: View {
    @ObservedObject var account: GoogleAccount
    @State private var draft = ""
    @State private var confirmingDisconnect = false

    var body: some View {
        VStack(spacing: 0) {
            if account.connected {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.email ?? "Conta Google").font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(account.unreadPartial ? "Não lidas: contagem parcial" : "Conversas não lidas: \(account.unread.count)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { Task { await account.refreshAll() } } label: { Image(systemName: "arrow.clockwise") }
                        .help("Atualizar conversas")
                    Button { confirmingDisconnect = true } label: { Image(systemName: "rectangle.portrait.and.arrow.right") }
                        .help("Desconectar conta e excluir tokens locais")
                }.padding(10)
                Divider()
            }
            if let error = account.error {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle")
                    Text(error).font(.caption)
                    Spacer()
                    Button("OK") { account.error = nil }.font(.caption)
                }.padding(10).background(.quaternary)
            }
            if !account.connected {
                connectView
            } else if let space = account.selected {
                conversation(space)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(account.spaces) { space in
                            Button {
                                draft = ""
                                account.select(space)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: space.spaceType == "DIRECT_MESSAGE" ? "person.crop.circle" : "bubble.left.and.bubble.right")
                                        .font(.title3).foregroundStyle(.secondary)
                                    Text(space.label).lineLimit(2).fontWeight(account.unread.contains(space.name) ? .semibold : .regular)
                                    Spacer()
                                    if account.unread.contains(space.name) {
                                        Circle().fill(.blue).frame(width: 7, height: 7)
                                    }
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                }
                                .padding(9).frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Divider()
                        }
                    }.padding(8)
                }
                if account.spaces.isEmpty { Text("Nenhuma conversa disponível ainda.").font(.caption).foregroundStyle(.secondary).padding() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { account.activate() }
        .onDisappear { account.pause() }
        .alert("Desconectar esta conta?", isPresented: $confirmingDisconnect) {
            Button("Cancelar", role: .cancel) {}
            Button("Desconectar", role: .destructive) { account.disconnect() }
        } message: { Text("Os tokens deste painel serão eliminados do Keychain local. A sessão do navegador não será encerrada.") }
    }

    private var connectView: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.shield").font(.system(size: 38)).foregroundStyle(.tint)
            Text("Google Chat").font(.title2.weight(.semibold))
            Text("Conecte sua conta no navegador oficial do Google. O painel não solicita sua senha.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if account.busy {
                ProgressView().controlSize(.small)
                Text("Aguardando autorização no navegador…").font(.caption)
                Button("Cancelar") { account.cancelConnect() }
            } else {
                Button("Conectar conta Google") { account.connect() }
                    .buttonStyle(.borderedProminent).disabled(!account.clientConfigured)
                Button(account.clientConfigured ? "Importar outro cliente OAuth…" : "Importar cliente OAuth…") { importClient() }
                    .buttonStyle(.bordered)
                if !account.clientConfigured {
                    Text("Use o JSON de um cliente OAuth do tipo aplicativo para computador criado no seu projeto Google Cloud.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Abrir Google Cloud Console") {
                        NSWorkspace.shared.open(URL(string: "https://console.cloud.google.com/apis/credentials")!)
                    }
                }
            }
        }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func conversation(_ space: ChatSpace) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button { draft = ""; account.back() } label: { Image(systemName: "chevron.left") }
                    .help("Voltar para conversas")
                Text(space.label).font(.headline).lineLimit(1)
                Spacer()
                Button { account.markRead() } label: { Image(systemName: "checkmark.circle") }
                    .help("Marcar mensagens carregadas como lidas")
            }.padding(10)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(account.messages) { message in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(message.author).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                Text(message.text ?? "[Conteúdo não textual]").font(.body).textSelection(.enabled)
                                if let time = ChatAPI.date(message.createTime) {
                                    Text(time.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                            .id(message.id)
                        }
                    }.padding(10)
                }.onChange(of: account.messages.last?.id) { _, id in
                    if let id { proxy.scrollTo(id, anchor: .bottom) }
                }
            }
            Divider()
            HStack(alignment: .bottom) {
                TextField("Mensagem", text: $draft, axis: .vertical).lineLimit(1...4)
                    .textFieldStyle(.roundedBorder).disabled(account.sending)
                Button {
                    let message = draft
                    Task { if await account.send(message), draft == message { draft = "" } }
                } label: { Image(systemName: "paperplane.fill") }
                    .buttonStyle(.borderedProminent)
                    .disabled(account.sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.utf8.count > 32_000)
                    .help("Enviar mensagem")
            }.padding(10)
        }
    }
    private func importClient() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            account.importClient(data)
        } catch { account.error = "Não foi possível ler o JSON." }
    }
}
