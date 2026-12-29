import XCTest

/// The page's dialogs, which the app shows its own way.
extension SmokeTests {
    func testAsksBeforeItDeletes() throws {
        try begin(in: .checkout)
        expect(messageBox, "The thread didn't open")
        openThreadActions()
        expect(menuItem("Delete"), "The menu has no way to delete it", within: 5)
        chooseMenuItem("Delete")
        let alert = app.alerts["Delete thread?"].firstMatch
        expect(alert, "It doesn't ask", within: 5)
        let words = alert.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '1 child thread'"))
        XCTAssertTrue(words.firstMatch.exists, "It doesn't say what goes with it")
        XCTAssertTrue(alert.buttons["Delete"].exists)
        alert.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(alert.goes(), "It stays open")
        // The page's is gone as well, or this wouldn't open.
        openThreadActions()
        expect(menuItem("Copy link"), "The page still waits", within: 5)
    }
}
