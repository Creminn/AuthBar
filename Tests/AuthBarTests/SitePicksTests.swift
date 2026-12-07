import XCTest
@testable import AuthBar

final class SitePicksTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!
    private let a = UUID(), b = UUID()

    override func setUp() {
        suite = "authbar.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testRememberMovesToFront() {
        let picks = SitePicks(defaults: defaults)
        let site = SiteKey.host("github.com")
        picks.remember(a, for: site)
        picks.remember(b, for: site)
        picks.remember(a, for: site)
        XCTAssertEqual(picks.accountIDs(for: site), [a, b])
        XCTAssertEqual(SitePicks(defaults: defaults).accountIDs(for: site), [a, b], "survives a new instance")
    }

    func testHostsAreSeparate() {
        let picks = SitePicks(defaults: defaults)
        picks.remember(a, for: .host("a.example.com"))
        XCTAssertEqual(picks.accountIDs(for: .host("b.example.com")), [])
        XCTAssertEqual(picks.accountIDs(for: .host("example.com")), [])
    }

    func testAppKeysDoNotCollideWithHosts() {
        let picks = SitePicks(defaults: defaults)
        picks.remember(a, for: .app("github.com"))
        XCTAssertEqual(picks.accountIDs(for: .host("github.com")), [])
        XCTAssertEqual(picks.accountIDs(for: .app("github.com")), [a])
    }

    func testForgetRemovesEverywhere() {
        let picks = SitePicks(defaults: defaults)
        picks.remember(a, for: .host("one.example"))
        picks.remember(b, for: .host("one.example"))
        picks.remember(a, for: .host("two.example"))
        picks.forget(accountID: a)
        XCTAssertEqual(picks.accountIDs(for: .host("one.example")), [b])
        XCTAssertEqual(picks.accountIDs(for: .host("two.example")), [])
        let stored = defaults.dictionary(forKey: "sitePicks") ?? [:]
        XCTAssertEqual(Array(stored.keys), ["one.example"], "empty sites are dropped")
    }

    func testMalformedDefaultsIgnored() {
        defaults.set("not a dictionary", forKey: "sitePicks")
        let picks = SitePicks(defaults: defaults)
        XCTAssertEqual(picks.accountIDs(for: .host("github.com")), [])
        defaults.set(["github.com": ["not-a-uuid", a.uuidString], "other": 5], forKey: "sitePicks")
        XCTAssertEqual(picks.accountIDs(for: .host("github.com")), [a])
        picks.remember(b, for: .host("github.com"))
        XCTAssertEqual(picks.accountIDs(for: .host("github.com")), [b, a])
    }

    func testDeletingAnAccountForgetsItsPicks() {
        let storage = MemoryStorage()
        let picks = SitePicks(defaults: defaults)
        let store = AccountStore(storage: storage, sitePicks: picks)
        let account = Account(issuer: "GitHub", name: "me", secret: Data([1]))
        XCTAssertEqual(store.add([account]), 1)
        picks.remember(account.id, for: .host("github.com"))
        store.delete(account)
        XCTAssertEqual(picks.accountIDs(for: .host("github.com")), [])
    }
}

private final class MemoryStorage: AccountStorage {
    private var data: Data?
    func read() -> (OSStatus, Data?) { data == nil ? (errSecItemNotFound, nil) : (errSecSuccess, data) }
    func add(_ new: Data) -> OSStatus {
        guard data == nil else { return errSecDuplicateItem }
        data = new
        return errSecSuccess
    }
    func update(_ new: Data) -> OSStatus {
        guard data != nil else { return errSecItemNotFound }
        data = new
        return errSecSuccess
    }
}
