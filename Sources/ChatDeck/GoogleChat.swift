import Foundation
import SwiftUI

struct ChatSpace: Decodable, Identifiable, Equatable {
    let name: String
    let displayName: String?
    let spaceType: String?
    let lastActiveTime: String?
    var id: String { name }
    var label: String {
        if let displayName, !displayName.isEmpty { return displayName }
        let suffix = name.split(separator: "/").last.map(String.init) ?? name
        return (spaceType == "DIRECT_MESSAGE" ? "Mensagem direta" : "Conversa") + " · " + String(suffix.suffix(6))
    }
}
struct ChatPerson: Decodable {
    let name: String?
    let displayName: String?
}
struct ChatMessage: Decodable, Identifiable {
    let name: String
    let text: String?
    let createTime: String?
    let sender: ChatPerson?
    var id: String { name }
    var author: String { sender?.displayName ?? sender?.name ?? "Usuário" }
}
struct ChatIdentity: Decodable { let sub: String; let email: String? }
struct SpaceReadState: Decodable { let lastReadTime: String? }

enum ChatAPI {
    static func request<T: Decodable>(_ path: String, token: String, method: String = "GET",
                                      query: [URLQueryItem] = [], body: Data? = nil) async throws -> T {
        var components = URLComponents(string: "https://chat.googleapis.com/v1/")!
        components.path += path
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else { throw GoogleFailure.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return try JSONDecoder().decode(T.self, from: try await GoogleHTTP.data(request))
    }
    static func identity(_ token: String) async throws -> ChatIdentity {
        var request = URLRequest(url: URL(string: "https://openidconnect.googleapis.com/v1/userinfo")!)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        return try JSONDecoder().decode(ChatIdentity.self, from: try await GoogleHTTP.data(request))
    }
    static func spaces(_ token: String) async throws -> [ChatSpace] {
        struct Page: Decodable { let spaces: [ChatSpace]?; let nextPageToken: String? }
        var result: [ChatSpace] = []
        var cursor: String?
        var seen = Set<String>()
        repeat {
            var query = [URLQueryItem(name: "pageSize", value: "100")]
            if let cursor { query.append(.init(name: "pageToken", value: cursor)) }
            let page: Page = try await request("spaces", token: token, query: query)
            result.append(contentsOf: page.spaces ?? [])
            cursor = page.nextPageToken
        } while cursor.map({ !$0.isEmpty && seen.insert($0).inserted }) == true
        return result.sorted { (date($0.lastActiveTime) ?? .distantPast) > (date($1.lastActiveTime) ?? .distantPast) }
    }
    static func messages(_ space: ChatSpace, token: String) async throws -> [ChatMessage] {
        struct Page: Decodable { let messages: [ChatMessage]? }
        let page: Page = try await request(space.name + "/messages", token: token,
                                           query: [.init(name: "pageSize", value: "50"), .init(name: "orderBy", value: "createTime DESC")])
        return Array((page.messages ?? []).reversed())
    }
    static func send(_ text: String, space: ChatSpace, token: String) async throws -> ChatMessage {
        let body = try JSONEncoder().encode(["text": text])
        return try await request(space.name + "/messages", token: token, method: "POST",
                                 query: [.init(name: "requestId", value: UUID().uuidString)], body: body)
    }
    static func readState(_ space: ChatSpace, token: String) async throws -> SpaceReadState {
        try await request("users/me/" + space.name + "/spaceReadState", token: token)
    }
    static func markRead(_ space: ChatSpace, time: String, token: String) async throws {
        let name = "users/me/" + space.name + "/spaceReadState"
        let body = try JSONEncoder().encode(["name": name, "lastReadTime": time])
        let _: SpaceReadState = try await request(name, token: token, method: "PATCH",
                                                 query: [.init(name: "updateMask", value: "lastReadTime")], body: body)
    }
    static func date(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }
}

@MainActor
final class GoogleAccount: ObservableObject {
    let id: UUID
    @Published private(set) var connected = false
    @Published private(set) var busy = false
    @Published private(set) var email: String?
    @Published private(set) var spaces: [ChatSpace] = []
    @Published private(set) var selected: ChatSpace?
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var unread: Set<String> = []
    @Published private(set) var unreadPartial = false
    @Published private(set) var sending = false
    @Published var error: String?
    @Published private(set) var clientConfigured = false
    var onUnread: ((Int) -> Void)?
    private var token: GoogleToken?
    private var refresh: Task<GoogleToken, Error>?
    private var loginTask: Task<Void, Never>?
    private var oauth: GoogleOAuth?
    private var poll: Task<Void, Never>?
    private var active = true
    private var generation = UUID()
    private var identity: ChatIdentity?
    private var selection = UUID()
    private var refreshingSpaces = false
    private var logoutKey: String { "chatdeck.pendingLogout." + id.uuidString }

    init(id: UUID) { self.id = id }

    func activate() {
        guard active else { return }
        do {
            clientConfigured = try ChatKeychain.client() != nil
            if UserDefaults.standard.bool(forKey: logoutKey) {
                try ChatKeychain.delete(ChatKeychain.account(id))
                UserDefaults.standard.removeObject(forKey: logoutKey)
            }
            if token == nil { token = try ChatKeychain.load(GoogleToken.self, account: ChatKeychain.account(id)) }
            connected = token != nil
            if connected { beginPolling() }
        } catch { self.error = error.localizedDescription }
    }
    func importClient(_ data: Data) {
        do { try ChatKeychain.saveClient(DesktopClient.parse(data)); clientConfigured = true; error = nil }
        catch { self.error = error.localizedDescription }
    }
    func connect() {
        guard active, !busy, !connected else { return }
        error = nil
        busy = true
        let generation = self.generation
        loginTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if self.generation == generation { self.busy = false; self.oauth = nil } }
            do {
                guard let client = try ChatKeychain.client() else { throw GoogleFailure.configuration }
                let flow = GoogleOAuth()
                self.oauth = flow
                let token = try await flow.authorize(client: client)
                try Task.checkCancellation()
                let identity = try await ChatAPI.identity(token.accessToken)
                try Task.checkCancellation()
                guard self.active, self.generation == generation else { return }
                try ChatKeychain.save(token, account: ChatKeychain.account(self.id))
                self.token = token
                self.identity = identity
                self.email = identity.email
                self.connected = true
                self.beginPolling()
            } catch is CancellationError {} catch {
                if self.generation == generation { self.error = error.localizedDescription }
            }
        }
    }
    func cancelConnect() {
        generation = UUID()
        loginTask?.cancel(); loginTask = nil
        oauth?.cancel(); oauth = nil
        busy = false
    }
    private func access() async throws -> String {
        guard active, let token else { throw GoogleFailure.notConnected }
        if token.expiration.timeIntervalSinceNow > 60 { return token.accessToken }
        let generation = self.generation
        let job: Task<GoogleToken, Error>
        if let refresh { job = refresh } else {
            job = Task { try await GoogleHTTP.token(["grant_type": "refresh_token", "refresh_token": token.refreshToken],
                                                    client: token.client, previousRefresh: token.refreshToken) }
            refresh = job
        }
        defer { if self.generation == generation { refresh = nil } }
        let updated = try await job.value
        guard active, self.generation == generation else { throw GoogleFailure.notConnected }
        try ChatKeychain.save(updated, account: ChatKeychain.account(id))
        self.token = updated
        return updated.accessToken
    }

    private func beginPolling() {
        guard poll == nil else { return }
        poll = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.active, self.connected else { return }
                await self.refreshAll()
                do { try await Task.sleep(nanoseconds: 30_000_000_000) } catch { return }
            }
        }
    }
    func refreshAll() async {
        guard active, connected, !refreshingSpaces else { return }
        refreshingSpaces = true
        let generation = self.generation
        defer { if self.generation == generation { refreshingSpaces = false } }
        do {
            let token = try await access()
            if identity == nil {
                let info = try await ChatAPI.identity(token)
                guard self.generation == generation else { return }
                identity = info; email = info.email
            }
            let all = try await ChatAPI.spaces(token)
            guard self.generation == generation else { return }
            spaces = all
            if let selected { await refreshMessages(selected, generation: generation, selection: selection) }
            var unread = Set<String>()
            var partial = all.count > 30
            for space in all.prefix(30) {
                guard self.generation == generation, !Task.isCancelled else { return }
                guard let latest = ChatAPI.date(space.lastActiveTime) else { partial = true; continue }
                do {
                    let state = try await ChatAPI.readState(space, token: token)
                    if latest > (ChatAPI.date(state.lastReadTime) ?? .distantPast) { unread.insert(space.name) }
                } catch { partial = true }
            }
            guard self.generation == generation else { return }
            self.unread = unread
            unreadPartial = partial
            onUnread?(unread.count)
            error = nil
        } catch {
            if self.generation == generation, !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
    func select(_ space: ChatSpace) {
        selected = space
        selection = UUID()
        messages = []
        let generation = self.generation, selection = self.selection
        Task { @MainActor [weak self] in await self?.refreshMessages(space, generation: generation, selection: selection) }
    }
    func back() { selected = nil; selection = UUID(); messages = [] }
    private func refreshMessages(_ space: ChatSpace, generation: UUID, selection: UUID) async {
        do {
            let token = try await access()
            let result = try await ChatAPI.messages(space, token: token)
            guard self.generation == generation, self.selection == selection else { return }
            messages = result
        } catch { if self.generation == generation, self.selection == selection { self.error = error.localizedDescription } }
    }
    func send(_ text: String) async -> Bool {
        guard active, connected, !sending, let space = selected,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf8.count <= 32_000 else { return false }
        let generation = self.generation, selection = self.selection
        sending = true
        defer { if self.generation == generation { sending = false } }
        do {
            let token = try await access()
            guard self.generation == generation, self.selection == selection else { return false }
            let message = try await ChatAPI.send(text, space: space, token: token)
            guard self.generation == generation else { return false }
            if self.selection == selection, !messages.contains(where: { $0.id == message.id }) { messages.append(message) }
            error = nil
            return true
        } catch {
            if self.generation == generation { self.error = error.localizedDescription }; return false
        }
    }
    func markRead() {
        guard let selected, let timestamp = messages.last?.createTime else { return }
        let generation = self.generation
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let token = try await self.access()
                guard self.generation == generation else { return }
                try await ChatAPI.markRead(selected, time: timestamp, token: token)
                guard self.generation == generation else { return }
                self.unread.remove(selected.name)
                self.onUnread?(self.unread.count)
            } catch { if self.generation == generation { self.error = error.localizedDescription } }
        }
    }
    func pause() {
        poll?.cancel(); poll = nil
        cancelConnect()
        refresh?.cancel(); refresh = nil
        refreshingSpaces = false; sending = false
        onUnread?(0)
    }
    func disconnect() {
        cancelConnect()
        poll?.cancel(); poll = nil
        refresh?.cancel(); refresh = nil
        connected = false; token = nil; identity = nil; email = nil
        spaces = []; messages = []; selected = nil; unread = []; unreadPartial = false
        refreshingSpaces = false; sending = false
        onUnread?(0)
        UserDefaults.standard.set(true, forKey: logoutKey)
        do {
            try ChatKeychain.delete(ChatKeychain.account(id))
            UserDefaults.standard.removeObject(forKey: logoutKey)
            error = nil
        }
        catch { self.error = "A sessão foi interrompida, mas a exclusão do Keychain falhou. " + error.localizedDescription }
    }
    func close() { active = false; disconnect() }
}
