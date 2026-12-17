import AppKit
import CryptoKit
import Foundation
import Network
import Security
import ChatDeckCore

enum GoogleFailure: LocalizedError {
    case configuration, keychain(OSStatus), authorization, timeout, invalidResponse, http(Int), notConnected
    var errorDescription: String? {
        switch self {
        case .configuration: return "Importe um JSON de cliente OAuth do tipo aplicativo para computador."
        case .keychain(let status): return "Falha no Keychain (\(status))."
        case .authorization: return "Autorização não concluída. Verifique o consentimento e as políticas do Workspace."
        case .timeout: return "O tempo de autenticação expirou."
        case .invalidResponse: return "Resposta inesperada do Google."
        case .http(let status): return "Google API: HTTP \(status). Verifique permissões, API ativada e consentimento."
        case .notConnected: return "Conta desconectada."
        }
    }
}

struct DesktopClient: Codable {
    let clientId: String
    let clientSecret: String
    enum CodingKeys: String, CodingKey { case clientId = "client_id", clientSecret = "client_secret" }
    struct File: Decodable { let installed: DesktopClient? }
    static func parse(_ data: Data) throws -> DesktopClient {
        guard let installed = try? JSONDecoder().decode(File.self, from: data).installed,
              installed.clientId.hasSuffix(".apps.googleusercontent.com"),
              !installed.clientSecret.isEmpty else { throw GoogleFailure.configuration }
        return installed
    }
}

struct GoogleToken: Codable {
    let accessToken: String
    let refreshToken: String
    let expiration: Date
    let client: DesktopClient
}

enum ChatKeychain {
    static let service = "dev.josericardodainese.chatdeck.google"
    private static let configuration = "desktop-client"
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false]
    }
    static func load<T: Decodable>(_ type: T.Type, account: String) throws -> T? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw GoogleFailure.keychain(status) }
        guard let data = result as? Data else { throw GoogleFailure.invalidResponse }
        return try JSONDecoder().decode(type, from: data)
    }
    static func save<T: Encodable>(_ value: T, account: String) throws {
        let data = try JSONEncoder().encode(value)
        let q = query(account)
        let status = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = q
            item[kSecValueData as String] = data
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw GoogleFailure.keychain(added) }
        } else if status != errSecSuccess { throw GoogleFailure.keychain(status) }
    }
    static func delete(_ account: String) throws {
        let status = SecItemDelete(query(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw GoogleFailure.keychain(status) }
    }
    static func client() throws -> DesktopClient? { try load(DesktopClient.self, account: configuration) }
    static func saveClient(_ client: DesktopClient) throws { try save(client, account: configuration) }
    static func account(_ id: UUID) -> String { "session-" + id.uuidString }
    static func purgeOrphans(keep: Set<UUID>) throws {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrSynchronizable as String: false, kSecMatchLimit as String: kSecMatchLimitAll,
                                kSecReturnAttributes as String: true]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return }
        guard status == errSecSuccess else { throw GoogleFailure.keychain(status) }
        guard let rows = result as? [[String: Any]] else { throw GoogleFailure.invalidResponse }
        let live = Set(keep.map(account))
        for row in rows {
            if let name = row[kSecAttrAccount as String] as? String,
               name.hasPrefix("session-"), !live.contains(name) { try delete(name) }
        }
    }
}

final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum GoogleHTTP {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }()
    static func data(_ request: URLRequest) async throws -> Data {
        guard let url = request.url, url.scheme == "https",
              ["oauth2.googleapis.com", "chat.googleapis.com", "openidconnect.googleapis.com"].contains(url.host ?? "") else {
            throw GoogleFailure.invalidResponse
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GoogleFailure.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw GoogleFailure.http(http.statusCode) }
        return data
    }
    static func token(_ parameters: [String: String], client: DesktopClient, previousRefresh: String? = nil) async throws -> GoogleToken {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var fields = parameters
        fields["client_id"] = client.clientId
        fields["client_secret"] = client.clientSecret
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = Data(fields.sorted { $0.key < $1.key }.map { key, value in
            (key.addingPercentEncoding(withAllowedCharacters: allowed) ?? "") + "=" +
            (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }.joined(separator: "&").utf8)
        struct Response: Decodable {
            let access_token: String; let refresh_token: String?; let expires_in: Double; let token_type: String
        }
        let response = try JSONDecoder().decode(Response.self, from: try await data(request))
        guard let refresh = response.refresh_token ?? previousRefresh, !refresh.isEmpty,
              response.token_type.lowercased() == "bearer", !response.access_token.isEmpty else { throw GoogleFailure.authorization }
        return GoogleToken(accessToken: response.access_token, refreshToken: refresh, expiration: Date().addingTimeInterval(response.expires_in), client: client)
    }
}

@MainActor
final class GoogleOAuth {
    static let scopes = ["openid", "email", "https://www.googleapis.com/auth/chat.spaces.readonly",
                         "https://www.googleapis.com/auth/chat.messages.readonly", "https://www.googleapis.com/auth/chat.messages.create",
                         "https://www.googleapis.com/auth/chat.users.readstate"]
    private var listener: NWListener?
    private var connections: [NWConnection] = []
    private var completion: CheckedContinuation<(String, String), Error>?
    private var timeout: Task<Void, Never>?
    private var state = ""
    private var redirect = ""
    private var browserOpened = false

    private static func nonce() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw GoogleFailure.authorization }
        return base64(Data(bytes))
    }
    private static func base64(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    func authorize(client: DesktopClient) async throws -> GoogleToken {
        let verifier = try Self.nonce()
        state = try Self.nonce()
        let challenge = Self.base64(Data(SHA256.hash(data: Data(verifier.utf8))))
        let (code, redirect): (String, String) = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                completion = continuation
                do {
                    let params = NWParameters.tcp
                    params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
                    let server = try NWListener(using: params)
                    listener = server
                    server.stateUpdateHandler = { [weak self, weak server] status in
                        Task { @MainActor in
                            guard let self, self.completion != nil else { return }
                            switch status {
                            case .ready:
                                guard !self.browserOpened, let port = server?.port else { return }
                                self.browserOpened = true
                                self.redirect = "http://127.0.0.1:\(port.rawValue)/oauth/callback"
                                var url = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
                                url.queryItems = [
                                    .init(name: "client_id", value: client.clientId),
                                    .init(name: "redirect_uri", value: self.redirect),
                                    .init(name: "response_type", value: "code"),
                                    .init(name: "scope", value: Self.scopes.joined(separator: " ")),
                                    .init(name: "state", value: self.state),
                                    .init(name: "code_challenge", value: challenge),
                                    .init(name: "code_challenge_method", value: "S256"),
                                    .init(name: "access_type", value: "offline"),
                                    .init(name: "prompt", value: "select_account consent")
                                ]
                                guard let destination = url.url, NSWorkspace.shared.open(destination) else {
                                    self.finish(.failure(GoogleFailure.authorization)); return
                                }
                            case .failed: self.finish(.failure(GoogleFailure.authorization))
                            default: break
                            }
                        }
                    }
                    server.newConnectionHandler = { [weak self] connection in
                        Task { @MainActor in
                            guard let self, self.completion != nil, self.connections.count < 16 else { connection.cancel(); return }
                            self.connections.append(connection)
                            connection.start(queue: .main)
                            self.receive(connection, buffer: Data())
                        }
                    }
                    server.start(queue: .main)
                    timeout = Task { @MainActor [weak self] in
                        do { try await Task.sleep(nanoseconds: 180_000_000_000) } catch { return }
                        self?.finish(.failure(GoogleFailure.timeout))
                    }
                    if Task.isCancelled { finish(.failure(CancellationError())) }
                } catch { finish(.failure(GoogleFailure.authorization)) }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancel() }
        }
        try Task.checkCancellation()
        return try await GoogleHTTP.token(["code": code, "redirect_uri": redirect, "code_verifier": verifier,
                                           "grant_type": "authorization_code"], client: client)
    }
    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, complete, error in
            Task { @MainActor in
                guard let self, self.completion != nil else { connection.cancel(); return }
                var next = buffer
                if let data { next.append(data) }
                guard next.count <= 16384, error == nil else { self.respond(connection, ok: false); return }
                if let text = String(data: next, encoding: .utf8), text.contains("\r\n\r\n") {
                    self.handle(connection, request: text)
                } else if complete { self.respond(connection, ok: false) }
                else { self.receive(connection, buffer: next) }
            }
        }
    }
    private func handle(_ connection: NWConnection, request: String) {
        let line = request.components(separatedBy: "\r\n").first ?? ""
        switch OAuthCallback.parse(requestLine: line, state: state) {
        case .invalid: respond(connection, ok: false)
        case .denied: respond(connection, ok: false, result: .failure(GoogleFailure.authorization))
        case .code(let code): respond(connection, ok: true, result: .success((code, redirect)))
        }
    }
    private func respond(_ connection: NWConnection, ok: Bool, result: Result<(String, String), Error>? = nil) {
        let body = ok ? "Retorne ao ChatDeck para concluir." : "Solicitacao invalida ou cancelada."
        let response = "HTTP/1.1 \(ok ? "200 OK" : "400 Bad Request")\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { [weak self] _ in
            connection.cancel()
            Task { @MainActor in
                self?.connections.removeAll { $0 === connection }
                if let result { self?.finish(result) }
            }
        })
    }
    func cancel() { finish(.failure(CancellationError())) }
    private func finish(_ result: Result<(String, String), Error>) {
        let pending = completion
        completion = nil
        timeout?.cancel(); timeout = nil
        listener?.cancel(); listener = nil
        connections.forEach { $0.cancel() }; connections.removeAll()
        pending?.resume(with: result)
    }
}
