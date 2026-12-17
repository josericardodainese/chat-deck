import XCTest
@testable import ChatDeckCore

final class DeckTests: XCTestCase {
    func testAddressValidation() {
        XCTAssertEqual(Panel.address("chat.google.com")?.absoluteString, "https://chat.google.com")
        XCTAssertNotNil(Panel.address("https://chat.google.com/u/2/"))
        XCTAssertNil(Panel.address("http://chat.google.com/"))
        XCTAssertNil(Panel.address("HTTP://example.com/"))
        XCTAssertFalse(Panel.isWebURL(URL(string: "http://example.com")!))
        XCTAssertTrue(Panel.isWebURL(URL(string: "https://example.com")!))
        XCTAssertNil(Panel.address("file:///tmp/private"))
        XCTAssertNil(Panel.address("javascript:alert(1)"))
        XCTAssertNil(Panel.address("https://user:secret@example.com"))
        XCTAssertTrue(Panel.isGoogleLogin(URL(string: "https://accounts.google.com/")!))
        XCTAssertFalse(Panel.isGoogleLogin(URL(string: "https://accounts.google.com.example.com")!))
        XCTAssertTrue(Panel.isGoogleLogin(URL(string: "https://accounts.google.com./")!))
    }

    func testProfileLockParsing() {
        XCTAssertEqual(ProfileLock.pid("mac-mini-12345"), 12345)
        XCTAssertNil(ProfileLock.pid("bad"))
        XCTAssertNil(ProfileLock.pid("mac-0"))
        XCTAssertNil(ProfileLock.pid("mac-no"))
        XCTAssertNil(ProfileLock.pid("-123"))
        XCTAssertNil(ProfileLock.pid("mac-2147483648"))
        XCTAssertTrue(Panel.isGoogleChat(URL(string: "https://chat.google.com/")!))
        XCTAssertFalse(Panel.isGoogleChat(URL(string: "https://chat.google.com.example.com/")!))
    }

    func testPersistence() {
        let suite = "ChatDeckTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DeckStorage(defaults: defaults)
        XCTAssertEqual(store.load().count, 1)
        let a = Panel(name: "Empresa", url: URL(string: "https://chat.google.com/u/1/")!, zoom: 0.75, weight: 2)
        let b = Panel(name: "Pessoal")
        XCTAssertNotEqual(a.id, b.id)
        store.save([a, b])
        XCTAssertEqual(store.load(), [a, b])
        let insecure = Panel(name: "HTTP", url: URL(string: "http://example.com")!)
        let login = Panel(name: "OAuth", url: URL(string: "https://accounts.google.com/")!)
        store.save([a, insecure, login])
        XCTAssertEqual(store.load(), [a])
    }

    func testLayoutAndResize() {
        let widths = DeckLayout.widths(weights: [1, 1, 1], available: 1200, minimum: 240)
        XCTAssertEqual(widths, [400, 400, 400])
        XCTAssertEqual(DeckLayout.resize(widths, divider: 0, delta: 300, minimum: 240), [560, 240, 400])
        XCTAssertEqual(DeckLayout.resize(widths, divider: 0, delta: -300, minimum: 240), [240, 560, 400])
        XCTAssertEqual(DeckLayout.widths(weights: [0, 0], available: 480, minimum: 240), [240, 240])
    }

    func testBadges() {
        XCTAssertEqual(UnreadCount.fromTitle("(12) Google Chat"), 12)
        XCTAssertNil(UnreadCount.fromTitle("Room 12"))
        XCTAssertEqual(UnreadCount.fromTitle("Chat (3) - Google Chat"), 3)
        XCTAssertEqual(UnreadCount.fromTitle("Google Chat (5)"), 5)
        XCTAssertNil(UnreadCount.fromTitle("Inbox (3) - Google Chat"))
        XCTAssertEqual(UnreadCount.fromTitle("Chat (3) - a@b.com - Gmail", gmail: true), 3)
        XCTAssertEqual(UnreadCount.fromTitle("Inbox (27) - a@b.com - Gmail", gmail: true), 27)
        XCTAssertEqual(UnreadCount.fromTitle("Inbox (3) - ana2@gmail.com - Gmail", gmail: true), 3)
        XCTAssertEqual(UnreadCount.fromTitle("Caixa de entrada (4) - a@empresa.com.br - Gmail", gmail: true), 4)
        XCTAssertNil(UnreadCount.fromTitle("(3) Reunião - a@b.com - Gmail", gmail: true))
        XCTAssertNil(UnreadCount.fromTitle("Inbox (3) promo - a@b.com - Gmail", gmail: true))
        XCTAssertNil(UnreadCount.fromTitle("Inbox - a@b.com - Gmail", gmail: true))
        XCTAssertNil(UnreadCount.fromTitle("Projeto (2) - Google Chat"))
        XCTAssertNil(UnreadCount.fromTitle("Chatbots (2)"))
        XCTAssertNil(UnreadCount.fromTitle("Google Chat"))
        XCTAssertTrue(Panel.supportsUnreadCount(URL(string: "https://mail.google.com/chat/u/0/")!))
        XCTAssertTrue(Panel.supportsUnreadCount(URL(string: "https://chat.google.com/")!))
        XCTAssertFalse(Panel.supportsUnreadCount(URL(string: "https://mail.google.com.example.com/")!))
        XCTAssertFalse(Panel.supportsUnreadCount(URL(string: "https://example.com/")!))
        XCTAssertEqual(UnreadCount.dockLabel([2, 5, 0]), "7")
        XCTAssertNil(UnreadCount.dockLabel([0, 0]))
        XCTAssertEqual(UnreadCount.dockLabel([999, 2]), "999+")
    }
}
