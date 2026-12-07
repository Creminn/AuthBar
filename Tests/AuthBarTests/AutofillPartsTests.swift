import XCTest
@testable import AuthBar

final class AutofillPartsTests: XCTestCase {
    func testDigitKeyCodes() {
        let expected: [Character: UInt16] = ["0": 29, "1": 18, "2": 19, "3": 20, "4": 21,
                                             "5": 23, "6": 22, "7": 26, "8": 28, "9": 25]
        for (digit, code) in expected {
            XCTAssertEqual(CodeTyper.keyCode(for: digit), code, String(digit))
        }
        XCTAssertNil(CodeTyper.keyCode(for: "a"))
        XCTAssertNil(CodeTyper.keyCode(for: " "))
        XCTAssertNil(CodeTyper.keyCode(for: "٣"), "only ASCII digits are typed")
    }

    func testRowBoxCountForSixBoxes() {
        let boxes = (0..<6).map { CGRect(x: 100 + CGFloat($0) * 40, y: 300, width: 34, height: 30) }
        XCTAssertEqual(FocusWatcher.rowBoxCount(of: boxes[0], among: boxes), 6)
        XCTAssertEqual(FocusWatcher.rowBoxCount(of: boxes[3], among: boxes), 6)
    }

    func testRowBoxCountIgnoresOtherRowsAndSizes() {
        let own = CGRect(x: 100, y: 300, width: 34, height: 30)
        let others = [
            own,
            CGRect(x: 140, y: 301, width: 35, height: 30),   // same row within tolerance
            CGRect(x: 100, y: 350, width: 34, height: 30),   // another row
            CGRect(x: 180, y: 300, width: 120, height: 30),  // a normal field beside it
        ]
        XCTAssertEqual(FocusWatcher.rowBoxCount(of: own, among: others), 2)
    }

    func testRowBoxCountIsZeroForWideFields() {
        let wide = CGRect(x: 100, y: 300, width: 240, height: 30)
        XCTAssertEqual(FocusWatcher.rowBoxCount(of: wide, among: [wide, wide.offsetBy(dx: 260, dy: 0)]), 0)
    }

    func testClicksAreIgnoredRightAfterASuggestionAppears() {
        let shown = Date(timeIntervalSince1970: 1_000)
        let clicks = ClickGuard(now: shown)
        XCTAssertFalse(clicks.accepts(now: shown))
        XCTAssertFalse(clicks.accepts(now: shown.addingTimeInterval(0.49)))
        XCTAssertTrue(clicks.accepts(now: shown.addingTimeInterval(0.5)))
        XCTAssertFalse(clicks.accepts(now: shown.addingTimeInterval(-5)), "clock went backwards")
    }

    /// A page can move its field, and the suggestion with it, under a click already on its way.
    func testMovingTheSuggestionRestartsTheWaitForClicks() {
        let shown = Date(timeIntervalSince1970: 1_000)
        var clicks = ClickGuard(now: shown)
        XCTAssertTrue(clicks.accepts(now: shown.addingTimeInterval(3)))
        let moved = shown.addingTimeInterval(3)
        clicks.moved(now: moved)
        XCTAssertFalse(clicks.accepts(now: moved.addingTimeInterval(0.2)))
        XCTAssertTrue(clicks.accepts(now: moved.addingTimeInterval(0.5)))
    }

    // MARK: What surrounds the focused element

    func testAFieldUnderAPageIsInWebContent() {
        XCTAssertEqual(FocusWatcher.surroundings(rolesUpward: ["AXTextField", "AXGroup", "AXWebArea"], truncated: false), .page(at: 2))
    }

    /// With no field focused, the page itself has focus: it still counts as web content.
    func testAFocusedPageIsInWebContent() {
        XCTAssertEqual(FocusWatcher.surroundings(rolesUpward: ["AXWebArea"], truncated: false), .page(at: 0))
    }

    func testTheNearestPageWins() {
        let roles = ["AXTextField", "AXWebArea", "AXGroup", "AXWebArea", "AXWindow", "AXApplication"]
        XCTAssertEqual(FocusWatcher.surroundings(rolesUpward: roles, truncated: false), .page(at: 1))
    }

    func testAFieldWhoseClimbReachesTheAppIsNative() {
        let roles = ["AXTextArea", "AXScrollArea", "AXWindow", "AXApplication"]
        XCTAssertEqual(FocusWatcher.surroundings(rolesUpward: roles, truncated: false), .native)
    }

    /// A read that failed or timed out part of the way up must not pass for "no page above".
    func testAClimbThatStopsShortIsUnknown() {
        XCTAssertEqual(FocusWatcher.surroundings(rolesUpward: ["AXTextField", "AXGroup"], truncated: false), .unknown)
        XCTAssertEqual(FocusWatcher.surroundings(rolesUpward: ["AXTextField", nil], truncated: false), .unknown)
        XCTAssertEqual(FocusWatcher.surroundings(rolesUpward: [], truncated: false), .unknown)
    }

    func testAClimbCutOffAtTheLimitIsUnknown() {
        let roles = Array(repeating: "AXGroup" as String?, count: 400)
        XCTAssertEqual(FocusWatcher.surroundings(rolesUpward: roles, truncated: true), .unknown)
        XCTAssertEqual(FocusWatcher.surroundings(rolesUpward: ["AXGroup", "AXApplication"], truncated: true), .unknown)
    }

    // MARK: Typing after the account list

    func testCodeIsTypedOnlyWhereTheAccountListWasOpened() {
        let github = SiteKey.host("github.com")
        XCTAssertTrue(AutofillController.isSameTarget(now: (site: github, pid: 42), site: github, pid: 42))
        XCTAssertFalse(AutofillController.isSameTarget(now: (site: github, pid: 43), site: github, pid: 42), "another app came forward")
        XCTAssertFalse(AutofillController.isSameTarget(now: (site: .host("evil.example"), pid: 42), site: github, pid: 42), "the tab or page changed")
        XCTAssertFalse(AutofillController.isSameTarget(now: (site: nil, pid: 42), site: github, pid: 42))
        XCTAssertFalse(AutofillController.isSameTarget(now: nil, site: github, pid: 42))
        XCTAssertFalse(AutofillController.isSameTarget(now: (site: github, pid: 42), site: github, pid: nil))
    }

    func testAnUnknownSiteStillNeedsTheSameApp() {
        XCTAssertTrue(AutofillController.isSameTarget(now: (site: nil, pid: 42), site: nil, pid: 42))
        XCTAssertFalse(AutofillController.isSameTarget(now: (site: nil, pid: 7), site: nil, pid: 42))
    }

    func testProbeOutputStripsControlCharacters() {
        var field = FieldSnapshot(role: "AXTextField", bundleID: "com.google.Chrome")
        field.inWebContent = true
        field.host = "example.com"
        field.pageTitle = "bad\u{1B}[2Jtitle\nnext"
        field.domID = "otp"
        let line = AutofillProbe.describe(field)
        XCTAssertFalse(line.unicodeScalars.contains { $0.properties.generalCategory == .control })
        XCTAssertTrue(line.contains("code-field=yes"))
        XCTAssertTrue(line.contains("site=example.com"))
        XCTAssertEqual(AutofillProbe.describe(nil), "no text field focused")
    }

    func testEveryChromiumBrowserCountsAsABrowser() {
        XCTAssertTrue(Browsers.chromium.isSubset(of: Browsers.all))
        XCTAssertTrue(Browsers.chromium.contains("com.google.Chrome"))
    }

    func testProbeShowsWhenAFieldHasNoSite() {
        var field = FieldSnapshot(role: "AXTextField", bundleID: "com.google.Chrome")
        field.inWebContent = true
        XCTAssertTrue(AutofillProbe.describe(field).contains("site=(none)"))
    }
}
