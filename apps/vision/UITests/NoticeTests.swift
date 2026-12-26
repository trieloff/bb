import XCTest

/// What the page says in passing, and above its message box.
extension SmokeTests {
    func testShowsThePagesNotices() throws {
        try begin(in: .search)
        expect(messageBox, "The thread didn't open")
        openThreadActions()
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

    /// Short things stand side by side, whichever part of the page says them.
    func testSaysShortThingsInOneLine() throws {
        #if os(iOS)
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom == .pad, "A wide page has one of them elsewhere")
        #else
            throw XCTSkip("A wide page has one of them elsewhere")
        #endif
        try begin(in: .search)
        let parent = app.buttons["Parent Fix the flaky checkout test"].firstMatch
        expect(parent, "The line above the box doesn't tell of it")
        try ask("lose/\(DemoThread.search.id)", Data())

        let notice = app.buttons["Environment unavailable"].firstMatch
        expect(notice, "Nothing says that it's gone")
        XCTAssertTrue(messageBox.goes(), "There's still a message box")
        expect(parent, "It no longer tells of the other thread")
        XCTAssertEqual(notice.frame.minY, parent.frame.minY, accuracy: 1, "They're two lines")
        XCTAssertEqual(notice.frame.height, parent.frame.height, accuracy: 1, "One is higher")
        XCTAssertLessThan(notice.frame.maxX, parent.frame.minX, "One covers the other")
        XCTAssertTrue(parent.isHittable && parent.frame.maxX < conversation.frame.maxX, "It's cut off")

        notice.tap()
        let more = app.staticTexts.matching(.init(format: "label CONTAINS %@", "still view this"))
        expect(more.firstMatch, "It doesn't tell more")
        XCTAssertTrue(parent.exists, "The other one went")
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
