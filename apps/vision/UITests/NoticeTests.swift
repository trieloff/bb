import XCTest

/// What the page says in passing, and above its message box.
extension SmokeTests {
    func testBringsBackASettledThread() throws {
        try begin(in: .toggle)
        expect(messageBox, "The thread didn't open")
        try ask("archive/\(DemoThread.toggle.id)", Data())

        let notice = app.staticTexts["Thread is settled"].firstMatch
        expect(notice, "Nothing says that it's settled")
        XCTAssertTrue(messageBox.goes(), "There's still a message box")
        app.buttons["Un-settle"].firstMatch.tap()
        expect(messageBox, "It doesn't come back")
        XCTAssertTrue(notice.goes(), "It still says so")
    }
}
