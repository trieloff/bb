import XCTest

/// What the page says in passing, and above its message box.
extension SmokeTests {
    func testShowsThePagesNotices() throws {
        try begin(in: .search)
        expect(messageBox, "The thread didn't open")
        threadActions.tap()
        expect(menuItem("Copy link"), "The menu has no way to copy it", within: 5)
        chooseMenuItem("Copy link")
        let notice = app.staticTexts["Thread link copied"].firstMatch
        expect(notice, "The page's notice doesn't show up", within: 5)
        XCTAssertTrue(notice.goes(within: 10), "It stays")
    }

    func testGoesToTheThreadThatStartedThisOne() throws {
        #if os(iOS)
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom == .pad, "A wide page has it beside the messages")
        #else
            throw XCTSkip("A wide page has it beside the messages")
        #endif
        try begin(in: .search)
        let chip = app.buttons["Parent Fix the flaky checkout test"].firstMatch
        expect(chip, "The line above the box doesn't tell of it")
        chip.tap()
        let message = "The checkout test fails about one run in five. Find out why."
        expect(conversation.staticTexts[message].firstMatch, "It doesn't open")
    }

    func testBringsBackAnArchivedThread() throws {
        try begin(in: .toggle)
        expect(messageBox, "The thread didn't open")
        try ask("archive/\(DemoThread.toggle.id)", Data())

        let notice = app.staticTexts["Thread is archived"].firstMatch
        expect(notice, "Nothing says that it's archived")
        XCTAssertTrue(messageBox.goes(), "There's still a message box")
        app.buttons["Unarchive"].firstMatch.tap()
        expect(messageBox, "It doesn't come back")
        XCTAssertTrue(notice.goes(), "It still says so")
    }
}
