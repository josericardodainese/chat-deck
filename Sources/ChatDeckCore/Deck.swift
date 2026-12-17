import Foundation

public struct Panel: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var url: URL
    public var zoom: Double
    public var weight: Double

    public init(id: UUID = UUID(), name: String, url: URL = URL(string: "https://chat.google.com/")!, zoom: Double = 0.85, weight: Double = 1) {
        self.id = id
        self.name = name
        self.url = url
        self.zoom = zoom
        self.weight = weight
    }

    public static func address(_ input: String) -> URL? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        // "javascript:…" or "mailto:…" carry a scheme; "host:8080" does not.
        let hasScheme = value.contains("://") || value.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*:(?![0-9])"#, options: .regularExpression) != nil
        let normalized = hasScheme ? value : "https://" + value
        guard let url = URL(string: normalized) else { return nil }
        return secure(url)
    }

    /// Panels only load over HTTPS; plain HTTP addresses are upgraded.
    public static func secure(_ url: URL) -> URL? {
        guard isWebURL(url) else { return nil }
        if url.scheme?.lowercased() == "https" { return url }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.scheme = "https"
        if components?.port == 80 { components?.port = nil }
        return components?.url
    }

    public static func isSecureWebURL(_ url: URL) -> Bool {
        isWebURL(url) && url.scheme?.lowercased() == "https"
    }

    public static func isWebURL(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "") &&
            !(url.host ?? "").isEmpty && url.user == nil && url.password == nil
    }

    public static func isGoogleLogin(_ url: URL) -> Bool {
        url.host?.lowercased() == "accounts.google.com"
    }
}

public enum DeckLayout {
    public static func widths(weights: [Double], available: Double, minimum: Double) -> [Double] {
        guard !weights.isEmpty else { return [] }
        // Every panel gets its minimum; distribute the remaining area according to its weight.
        let extra = max(0, available - minimum * Double(weights.count))
        let safe = weights.map { $0.isFinite ? max(0, $0) : 0 }
        let total = safe.reduce(0, +)
        return safe.map { minimum + extra * (total > 0 ? $0 / total : 1 / Double(safe.count)) }
    }

    public static func resize(_ widths: [Double], divider: Int, delta: Double, minimum: Double) -> [Double] {
        guard divider >= 0, divider + 1 < widths.count else { return widths }
        var next = widths
        let shift = min(max(delta, minimum - next[divider]), next[divider + 1] - minimum)
        next[divider] += shift
        next[divider + 1] -= shift
        return next
    }
}

public enum UnreadCount {
    // Only explicit numeric title badges, not arbitrary numbers in conversation titles.
    public static func fromTitle(_ title: String) -> Int? {
        guard let range = title.range(of: #"^\s*\([0-9]{1,5}\)"#, options: .regularExpression) else { return nil }
        return Int(title[range].filter { $0.isNumber })
    }

    public static func dockLabel(_ counts: [Int]) -> String? {
        let total = counts.reduce(0) { $0 + min(999, max(0, $1)) }
        return total == 0 ? nil : (total > 999 ? "999+" : String(total))
    }
}

public struct DeckStorage {
    private let defaults: UserDefaults
    private let key = "chatdeck.panels.v1"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func load() -> [Panel] {
        if let data = defaults.data(forKey: key),
           let panels = try? JSONDecoder().decode([Panel].self, from: data),
           !panels.isEmpty {
            var seen = Set<UUID>()
            let valid = panels.compactMap { panel -> Panel? in
                guard seen.insert(panel.id).inserted, let url = Panel.secure(panel.url) else { return nil }
                var copy = panel
                copy.url = url
                return copy
            }
            if !valid.isEmpty { return valid }
        }
        return [Panel(name: "Chat 1")]
    }

    public func save(_ panels: [Panel]) {
        if let data = try? JSONEncoder().encode(panels) { defaults.set(data, forKey: key) }
    }
}
