import Foundation

public struct Panel: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var url: URL
    public var zoom: Double
    public var weight: Double
    public var zen: Bool
    public var icon: String
    public var iconImage: Data?
    public var showName: Bool

    public init(id: UUID = UUID(), name: String, url: URL = URL(string: "https://chat.google.com/")!, zoom: Double = 0.85, weight: Double = 1, zen: Bool = false, icon: String = "bubble.left.and.bubble.right", iconImage: Data? = nil, showName: Bool = true) {
        self.id = id
        self.name = name
        self.url = url
        self.zoom = zoom
        self.weight = weight
        self.zen = zen
        self.icon = icon
        self.iconImage = iconImage
        self.showName = showName
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, url, zoom, weight, zen, icon, iconImage, showName
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        url = try container.decode(URL.self, forKey: .url)
        zoom = try container.decodeIfPresent(Double.self, forKey: .zoom) ?? 0.85
        weight = try container.decodeIfPresent(Double.self, forKey: .weight) ?? 1
        zen = try container.decodeIfPresent(Bool.self, forKey: .zen) ?? false
        icon = try container.decodeIfPresent(String.self, forKey: .icon) ?? "bubble.left.and.bubble.right"
        iconImage = try container.decodeIfPresent(Data.self, forKey: .iconImage)
        showName = try container.decodeIfPresent(Bool.self, forKey: .showName) ?? true
    }

    public static func address(_ input: String) -> URL? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let normalized = value.contains("://") ? value : "https://" + value
        guard let url = URL(string: normalized), isWebURL(url) else { return nil }
        return url
    }

    public static func isWebURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" &&
            !(url.host ?? "").isEmpty && url.user == nil && url.password == nil
    }

    /// Google Chat and Gmail (which embeds Chat) expose unread totals in the page title.
    public static func supportsUnreadCount(_ url: URL) -> Bool {
        guard isWebURL(url), let host = url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) else { return false }
        return host == "chat.google.com" || host == "mail.google.com"
    }

    public static func isGoogleChat(_ url: URL) -> Bool {
        isWebURL(url) && url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) == "chat.google.com"
    }

    public static func isGoogleLogin(_ url: URL) -> Bool {
        url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) == "accounts.google.com"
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
    // Only explicit numeric title badges, not arbitrary numbers in conversation titles:
    // "(3) Google Chat" or a known Google label followed by the count, e.g. "Chat (3) - …".
    private static let chatPatterns = [
        #"^\s*\(([0-9]{1,5})\)"#,
        #"^\s*(?:Google Chat|Chat|Bate-papo)\s*\(([0-9]{1,5})\)(?:\s|$)"#
    ]
    // Gmail message titles start with the subject, so require the full list-view shape
    // "Inbox (3) - user@example.com - Gmail".
    private static let gmailPatterns = [
        #"^\s*(?:Inbox|Caixa de entrada|Entrada|Chat|Bate-papo)\s*\(([0-9]{1,5})\) - [^\s@]+@[^\s@]+ - Gmail(?:\s|$)"#
    ]

    public static func fromTitle(_ title: String, gmail: Bool = false) -> Int? {
        for pattern in gmail ? gmailPatterns : chatPatterns {
            // Labels contain no parentheses, so the first "(N)" in the match is the count.
            if let range = title.range(of: pattern, options: [.regularExpression, .caseInsensitive]),
               let count = title[range].range(of: #"\([0-9]{1,5}\)"#, options: .regularExpression) {
                return Int(title[count].filter(\.isASCII).filter(\.isNumber))
            }
        }
        return nil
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
            let valid = panels.filter { seen.insert($0.id).inserted && Panel.isWebURL($0.url) && !Panel.isGoogleLogin($0.url) }
            if !valid.isEmpty { return valid }
        }
        return [Panel(name: "Chat 1")]
    }

    public func save(_ panels: [Panel]) {
        if let data = try? JSONEncoder().encode(panels) { defaults.set(data, forKey: key) }
    }
}
