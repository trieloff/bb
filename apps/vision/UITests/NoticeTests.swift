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

    /// The title says which one it is, and the open header leads there.
    func testGoesToTheThreadThatStartedThisOne() throws {
        try begin(in: .search)
        let title = threadTitle
        expect(title, "There's no title")
        let parent = "Fix the flaky checkout test"
        XCTAssertTrue(until { title.value as? String == "Parent, \(parent)" }, "\(title.value ?? "")")
        openHeader()
        app.buttons["header-origin"].firstMatch.tap()
        let message = "The checkout test fails about one run in five. Find out why."
        expect(conversation.staticTexts[message].firstMatch, "It doesn't open")
        XCTAssertNotEqual(title.value as? String, "Parent, \(parent)", "It belongs to itself")
    }

    /// The page tells of the other thread as well, in a pill the title makes up for.
    func testTellsWhyNothingCanBeWritten() throws {
        try begin(in: .search)
        expect(messageBox, "There's no message box")
        XCTAssertFalse(app.buttons["chip"].exists, "There's a pill of the page's")
        try ask("lose/\(DemoThread.search.id)", Data())
        let notice = app.buttons["Environment unavailable"].firstMatch
        expect(notice, "Nothing says that it's gone")
        XCTAssertTrue(messageBox.goes(), "There's still a message box")
        notice.tap()
        let more = app.staticTexts.matching(.init(format: "label CONTAINS %@", "still view this"))
        expect(more.firstMatch, "It doesn't tell more")
    }

    /// It's on the list as ever, but the place it worked at is gone.
    func testHasNoMessageBoxWhileItsPlaceIsGone() throws {
        try begin(in: .search)
        expect(messageBox, "There's no message box")
        try ask("place/\(DemoThread.search.id)/gone", Data())
        XCTAssertTrue(messageBox.goes(), "There's still a message box")
        expect(app.buttons["Environment unavailable"].firstMatch, "Nothing says why")
        try ask("place/\(DemoThread.search.id)/back", Data())
        expect(messageBox, "It doesn't come back")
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
