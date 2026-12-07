import XCTest
@testable import AuthBar

final class AccountMatcherTests: XCTestCase {
    private let github = Account(issuer: "GitHub", name: "first", secret: Data([1]))
    private let google = Account(issuer: "Google", name: "me@example.com", secret: Data([2]))
    private let amazon = Account(issuer: "Amazon Web Services", name: "root", secret: Data([3]))
    private let aws = Account(issuer: "AWS", name: "iam", secret: Data([4]))
    private let github2 = Account(issuer: "GitHub", name: "second", secret: Data([5]))
    private let noIssuer = Account(issuer: "", name: "example", secret: Data([6]))
    private let punctuation = Account(issuer: "--", name: "example", secret: Data([7]))
    private var all: [Account] { [github, google, amazon, aws, github2, noIssuer, punctuation] }

    private func candidates(_ host: String, remembered: [UUID] = []) -> [Candidate] {
        AccountMatcher.candidates(for: .host(host), accounts: all, remembered: remembered)
    }

    func testRegistrableDomain() {
        XCTAssertEqual(AccountMatcher.registrableDomain(of: "accounts.google.com"), "google.com")
        XCTAssertEqual(AccountMatcher.registrableDomain(of: "github.com"), "github.com")
        XCTAssertEqual(AccountMatcher.registrableDomain(of: "www.example.co.uk"), "example.co.uk")
        XCTAssertEqual(AccountMatcher.registrableDomain(of: "a.b.example.com.tr"), "example.com.tr")
        XCTAssertNil(AccountMatcher.registrableDomain(of: "localhost"))
        XCTAssertNil(AccountMatcher.registrableDomain(of: "192.168.1.10"))
        XCTAssertEqual(AccountMatcher.registrableDomain(of: "GitHub.com."), "github.com")
    }

    func testGuessByIssuer() {
        XCTAssertEqual(candidates("github.com"),
                       [Candidate(account: github, kind: .guess), Candidate(account: github2, kind: .guess)])
    }

    func testGuessByFirstWord() {
        XCTAssertEqual(candidates("signin.aws.amazon.com"), [Candidate(account: amazon, kind: .guess)])
    }

    func testNoGuessFromSubdomain() {
        XCTAssertEqual(candidates("github.evil.com"), [])
    }

    func testNoGuessFromContainment() {
        XCTAssertEqual(candidates("github-login.com"), [])
        XCTAssertEqual(candidates("mygithub.com"), [])
    }

    func testNoGuessOnSharedHosting() {
        for host in ["evil.github.io", "github.io", "x.herokuapp.com"] {
            XCTAssertTrue(AccountMatcher.isSharedHosting(host), host)
            XCTAssertEqual(candidates(host), [], host)
        }
        XCTAssertFalse(AccountMatcher.isSharedHosting("github.com"))
        XCTAssertFalse(AccountMatcher.isSharedHosting("notgithub.io"))
    }

    func testNoGuessForApps() {
        XCTAssertEqual(AccountMatcher.candidates(for: .app("com.github.GitHubClient"), accounts: all, remembered: []), [])
    }

    func testOddHosts() {
        for host in ["localhost", "192.168.1.10", ""] {
            XCTAssertEqual(candidates(host), [], host)
        }
    }

    func testRememberedFirstThenGuesses() {
        XCTAssertEqual(candidates("github.com", remembered: [github2.id]),
                       [Candidate(account: github2, kind: .remembered), Candidate(account: github, kind: .guess)])
    }

    func testRememberedIgnoresMissingAccounts() {
        XCTAssertEqual(candidates("example.org", remembered: [UUID(), google.id]),
                       [Candidate(account: google, kind: .remembered)])
    }

    func testRememberedWorksForAppsAndOddHosts() {
        XCTAssertEqual(AccountMatcher.candidates(for: .app("com.apple.Terminal"), accounts: all, remembered: [aws.id]),
                       [Candidate(account: aws, kind: .remembered)])
        XCTAssertEqual(candidates("localhost", remembered: [aws.id]), [Candidate(account: aws, kind: .remembered)])
    }

    func testEmptyIssuerNeverGuessed() {
        XCTAssertEqual(candidates("example.com"), [])
    }

    func testSiteKeyForWebContent() {
        let web = FieldSnapshot(role: "AXTextField", inWebContent: true, scheme: "https", host: "GitHub.com.", bundleID: "com.google.Chrome")
        XCTAssertEqual(SiteKey(snapshot: web), .host("github.com"))
        XCTAssertEqual(SiteKey(snapshot: web)?.storageKey, "github.com")
        XCTAssertEqual(SiteKey(snapshot: web)?.displayName, "github.com")
    }

    func testSiteKeyForNativeFields() {
        let native = FieldSnapshot(role: "AXTextField", bundleID: "com.apple.Terminal")
        XCTAssertEqual(SiteKey(snapshot: native), .app("com.apple.Terminal"))
        XCTAssertEqual(SiteKey(snapshot: native)?.storageKey, "app:com.apple.Terminal")
        XCTAssertEqual(SiteKey(snapshot: native)?.displayName, "Terminal")
    }

    /// A page must never be able to pass as "the browser": that key is shared by every page in it.
    func testWebContentWithoutAHostHasNoSiteKey() {
        let srcdocFrame = FieldSnapshot(role: "AXTextField", inWebContent: true, host: nil, bundleID: "com.google.Chrome")
        XCTAssertNil(SiteKey(snapshot: srcdocFrame))
        let emptyHost = FieldSnapshot(role: "AXTextField", inWebContent: true, host: "", bundleID: "com.google.Chrome")
        XCTAssertNil(SiteKey(snapshot: emptyHost))
    }

    func testFieldWithUnknownSurroundingsHasNoSiteKey() {
        // Nested too deep to tell whether it sits in a page.
        let deep = FieldSnapshot(role: "AXTextField", ancestryComplete: false, bundleID: "com.google.Chrome")
        XCTAssertNil(SiteKey(snapshot: deep))
    }

    /// In a browser a code field is always in a page. Whatever else has focus there (the
    /// address bar, nothing readable at all) must not create a key shared by every page.
    func testABrowserItselfIsNeverASite() {
        for browser in ["com.google.Chrome", "company.thebrowser.Browser", "com.apple.Safari", "org.mozilla.firefox"] {
            let toolbar = FieldSnapshot(role: "AXTextField", bundleID: browser)
            XCTAssertNil(SiteKey(snapshot: toolbar), browser)
            let nothingReadable = FieldSnapshot(role: "", bundleID: browser)
            XCTAssertNil(SiteKey(snapshot: nothingReadable), browser)
        }
    }

    func testAPageInABrowserStillGetsItsHost() {
        let page = FieldSnapshot(role: "AXTextField", inWebContent: true, scheme: "https", host: "github.com", bundleID: "org.mozilla.firefox")
        XCTAssertEqual(SiteKey(snapshot: page), .host("github.com"))
    }

    private func page(_ scheme: String?, port: Int? = nil) -> FieldSnapshot {
        FieldSnapshot(role: "AXTextField", inWebContent: true, scheme: scheme, host: "github.com", port: port, bundleID: "com.google.Chrome")
    }

    /// A plain http page can be anyone on the network answering under the real name.
    func testOnlyHTTPSPagesAreSites() {
        XCTAssertEqual(SiteKey(snapshot: page("https")), .host("github.com"))
        XCTAssertEqual(SiteKey(snapshot: page("HTTPS")), .host("github.com"))
        XCTAssertNil(SiteKey(snapshot: page("http")))
        XCTAssertNil(SiteKey(snapshot: page("ftp")))
        XCTAssertNil(SiteKey(snapshot: page(nil)))
    }

    /// Another port on the same machine can be another program altogether.
    func testAnotherPortIsAnotherSite() {
        XCTAssertEqual(SiteKey(snapshot: page("https", port: 443)), .host("github.com"))
        XCTAssertEqual(SiteKey(snapshot: page("https", port: 8443)), .host("github.com:8443"))
        XCTAssertEqual(SiteKey(snapshot: page("https", port: 8443))?.displayName, "github.com:8443")
    }

    func testAPortDoesNotChangeHowTheAccountListIsOrdered() {
        XCTAssertEqual(candidates("github.com:8443"), candidates("github.com"))
        XCTAssertFalse(candidates("github.com:8443").isEmpty)
        XCTAssertEqual(candidates("github.github.io:8443"), [])
    }

    /// Any app that opens web links is treated as a browser, whether or not it is on the list.
    func testAnAppThatOpensWebLinksIsNeverASite() {
        var unlisted = FieldSnapshot(role: "AXTextField", bundleID: "com.example.NewBrowser")
        XCTAssertEqual(SiteKey(snapshot: unlisted), .app("com.example.NewBrowser"))
        unlisted.appOpensWebLinks = true
        XCTAssertNil(SiteKey(snapshot: unlisted))
    }

    func testHostIsIgnoredOutsideWebContent() {
        let odd = FieldSnapshot(role: "AXTextField", inWebContent: false, host: "github.com", bundleID: "com.example.App")
        XCTAssertEqual(SiteKey(snapshot: odd), .app("com.example.App"))
    }
}
