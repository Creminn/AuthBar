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
}
