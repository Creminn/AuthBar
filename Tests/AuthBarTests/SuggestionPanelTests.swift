import XCTest
@testable import AuthBar

final class SuggestionPanelTests: XCTestCase {
    func testPanelOriginBelowField() {
        // AX frame: 100 pt from the top of a 1000 pt tall primary screen.
        let field = CGRect(x: 200, y: 100, width: 300, height: 30)
        let visible = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        let origin = SuggestionPanel.origin(for: CGSize(width: 300, height: 60), near: field,
                                            primaryHeight: 1000, visibleFrame: visible)
        XCTAssertEqual(origin, CGPoint(x: 200, y: 1000 - 130 - 6 - 60))
    }

    func testPanelOriginFlipsAboveAtScreenBottom() {
        let field = CGRect(x: 200, y: 960, width: 300, height: 30)   // 10 pt above the bottom edge
        let visible = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        let origin = SuggestionPanel.origin(for: CGSize(width: 300, height: 60), near: field,
                                            primaryHeight: 1000, visibleFrame: visible)
        XCTAssertEqual(origin, CGPoint(x: 200, y: 1000 - 960 + 6))
    }

    func testPanelOriginClampsHorizontally() {
        let field = CGRect(x: 1500, y: 100, width: 300, height: 30)
        let visible = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        let origin = SuggestionPanel.origin(for: CGSize(width: 300, height: 60), near: field,
                                            primaryHeight: 1000, visibleFrame: visible)
        XCTAssertEqual(origin.x, 1600 - 300 - 8)
    }

    /// Return in the account list must not pick an account the user has not chosen: the top
    /// row starts selected only when that account was already used on this site.
    func testAccountListPreselectsOnlyAnAccountUsedOnTheSite() {
        let account = Account(issuer: "GitHub", name: "me", secret: Data([1]))
        XCTAssertEqual(SuggestionPanel.initialSelection(for: [.init(account: account, kind: .remembered)]), 0)
        XCTAssertNil(SuggestionPanel.initialSelection(for: [.init(account: account, kind: .guess)]))
        XCTAssertNil(SuggestionPanel.initialSelection(for: [.init(account: account, kind: nil)]))
        XCTAssertNil(SuggestionPanel.initialSelection(for: []))
    }

    func testArrowKeysMoveTheSelectionFromNothing() {
        XCTAssertEqual(SuggestionPanel.selection(after: .down, from: nil, count: 3), 0)
        XCTAssertEqual(SuggestionPanel.selection(after: .down, from: 0, count: 3), 1)
        XCTAssertEqual(SuggestionPanel.selection(after: .down, from: 2, count: 3), 2)
        XCTAssertEqual(SuggestionPanel.selection(after: .up, from: 1, count: 3), 0)
        XCTAssertEqual(SuggestionPanel.selection(after: .up, from: 0, count: 3), 0)
        XCTAssertNil(SuggestionPanel.selection(after: .up, from: nil, count: 3))
        XCTAssertNil(SuggestionPanel.selection(after: .down, from: nil, count: 0))
    }


    /// With an account already used on the site, the others must stay within reach.
    func testSuggestionOffersAnotherAccountBelowTheRememberedOnes() {
        let first = SuggestionPanel.Row(account: Account(issuer: "GitHub", name: "work", secret: Data([1])), kind: .remembered)
        let second = SuggestionPanel.Row(account: Account(issuer: "GitHub", name: "home", secret: Data([2])), kind: .remembered)
        XCTAssertEqual(SuggestionPanel.entries(for: []), [.choose])
        XCTAssertEqual(SuggestionPanel.entries(for: [first]), [.account(first.id), .other])
        XCTAssertEqual(SuggestionPanel.entries(for: [first, second]), [.account(first.id), .account(second.id), .other])
    }
}
