import XCTest
@testable import AuthBar

final class PageContentSwitchTests: XCTestCase {
    private let chrome = PageContentSwitch.Browser(pid: 500, launched: 1_000)

    func testABrowserThatWasOffIsAskedOnceAndHandedBack() {
        var book = PageContentSwitch()
        XCTAssertTrue(book.needsLook(chrome))
        XCTAssertTrue(book.shouldAsk(chrome, alreadyOn: false))
        book.asked(chrome, succeeded: true)
        XCTAssertFalse(book.needsLook(chrome))
        XCTAssertEqual(book.toHandBack, [chrome])
    }

    /// Someone else (a screen reader) switched it on: it is not ours to switch off.
    func testABrowserAlreadyOnIsLeftAlone() {
        var book = PageContentSwitch()
        XCTAssertFalse(book.shouldAsk(chrome, alreadyOn: true))
        XCTAssertFalse(book.needsLook(chrome))
        XCTAssertEqual(book.toHandBack, [])
    }

    /// A browser that is still starting up may refuse; detection must not stay dead in it.
    func testAFailedRequestIsTriedAgain() {
        var book = PageContentSwitch()
        XCTAssertTrue(book.shouldAsk(chrome, alreadyOn: false))
        book.asked(chrome, succeeded: false)
        XCTAssertTrue(book.needsLook(chrome))
        XCTAssertTrue(book.shouldAsk(chrome, alreadyOn: false))
        XCTAssertEqual(book.toHandBack, [], "nothing to hand back until a request went through")
        book.asked(chrome, succeeded: true)
        XCTAssertEqual(book.toHandBack, [chrome])
    }

    func testABrowserThatKeepsRefusingIsLeftAloneInTheEnd() {
        var book = PageContentSwitch()
        for _ in 0..<PageContentSwitch.maxAttempts {
            XCTAssertTrue(book.shouldAsk(chrome, alreadyOn: false))
            book.asked(chrome, succeeded: false)
        }
        XCTAssertFalse(book.shouldAsk(chrome, alreadyOn: false))
        XCTAssertFalse(book.needsLook(chrome))
    }

    /// AuthBar was quit or killed without handing the switch back: the next run still knows it is ours.
    func testABrowserSwitchedOnInAnEarlierRunIsStillHandedBack() {
        var book = PageContentSwitch(ours: [chrome])
        XCTAssertFalse(book.shouldAsk(chrome, alreadyOn: true))
        XCTAssertEqual(book.toHandBack, [chrome])
    }

    func testARestartedBrowserIsADifferentBrowser() {
        var book = PageContentSwitch(ours: [chrome])
        let restarted = PageContentSwitch.Browser(pid: 500, launched: 2_000)
        XCTAssertFalse(book.shouldAsk(restarted, alreadyOn: true))
        XCTAssertEqual(book.toHandBack, [chrome], "the new one was on by someone else's doing")
    }

    func testOnlyWhatWasReturnedIsForgotten() {
        let arc = PageContentSwitch.Browser(pid: 600, launched: 1_500)
        var book = PageContentSwitch(ours: [chrome, arc])
        book.handedBack(chrome)
        XCTAssertEqual(book.toHandBack, [arc])
        // After a stop, a browser is looked at afresh.
        book.reset()
        XCTAssertTrue(book.needsLook(chrome))
    }

    func testStoredFormSurvivesARoundTripAndIgnoresJunk() {
        let book = PageContentSwitch(ours: [chrome])
        XCTAssertEqual(PageContentSwitch.decode(book.stored), [chrome])
        XCTAssertEqual(PageContentSwitch.decode(nil), [])
        XCTAssertEqual(PageContentSwitch.decode("junk"), [])
        XCTAssertEqual(PageContentSwitch.decode(["500", "x:y", "500:1000:7", 12] as [Any]), [])
    }
}
