import XCTest
@testable import ChatDeckCore

final class DeckTests: XCTestCase {
    func testAddressValidation() {
        XCTAssertEqual(Panel.address("chat.google.com")?.absoluteString, "https://chat.google.com")
        XCTAssertNotNil(Panel.address("https://chat.google.com/u/2/"))
        XCTAssertNil(Panel.address("file:///tmp/private"))
        XCTAssertNil(Panel.address("javascript:alert(1)"))
        XCTAssertNil(Panel.address("mailto:a@example.com"))
        XCTAssertEqual(Panel.address("localhost:8443/x")?.absoluteString, "https://localhost:8443/x")
        XCTAssertNil(Panel.address("https://user:secret@example.com"))
        XCTAssertEqual(Panel.address("http://chat.google.com/u/1/")?.absoluteString, "https://chat.google.com/u/1/")
        XCTAssertEqual(Panel.address("http://example.com:80/x")?.absoluteString, "https://example.com/x")
        XCTAssertTrue(Panel.isSecureWebURL(URL(string: "https://chat.google.com/")!))
        XCTAssertFalse(Panel.isSecureWebURL(URL(string: "http://chat.google.com/")!))
        XCTAssertTrue(Panel.isGoogleLogin(URL(string: "https://accounts.google.com/")!))
        XCTAssertFalse(Panel.isGoogleLogin(URL(string: "https://accounts.google.com.example.com")!))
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
        let legacy = Panel(name: "Antigo", url: URL(string: "http://chat.google.com/")!)
        store.save([legacy])
        XCTAssertEqual(store.load().first?.url.absoluteString, "https://chat.google.com/")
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
        XCTAssertEqual(UnreadCount.dockLabel([2, 5, 0]), "7")
        XCTAssertNil(UnreadCount.dockLabel([0, 0]))
        XCTAssertEqual(UnreadCount.dockLabel([999, 2]), "999+")
    }
}
