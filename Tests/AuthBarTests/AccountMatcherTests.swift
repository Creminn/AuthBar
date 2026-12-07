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

    func testSiteKey() {
        let web = FieldSnapshot(role: "AXTextField", host: "GitHub.com.", bundleID: "com.google.Chrome")
        XCTAssertEqual(SiteKey(snapshot: web), .host("github.com"))
        XCTAssertEqual(SiteKey(snapshot: web).storageKey, "github.com")
        XCTAssertEqual(SiteKey(snapshot: web).displayName, "github.com")
        let native = FieldSnapshot(role: "AXTextField", bundleID: "com.apple.Terminal")
        XCTAssertEqual(SiteKey(snapshot: native), .app("com.apple.Terminal"))
        XCTAssertEqual(SiteKey(snapshot: native).storageKey, "app:com.apple.Terminal")
        XCTAssertEqual(SiteKey(snapshot: native).displayName, "Terminal")
        let emptyHost = FieldSnapshot(role: "AXTextField", host: "", bundleID: "com.google.Chrome")
        XCTAssertEqual(SiteKey(snapshot: emptyHost), .app("com.google.Chrome"))
    }
}
