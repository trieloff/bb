import XCTest

/// What the page says in passing, and above its message box.
extension SmokeTests {
    func testShowsThePagesNotices() throws {
        try launchConnected()
        listed("Speed up the search index").tap()
        expect(messageBox, "The thread didn't open")
        tap(.actions)
        expect(menuItem("Copy link"), "The menu has no way to copy it", within: 5)
        menuItem("Copy link").tap()
        let notice = app.staticTexts["Thread link copied"].firstMatch
        expect(notice, "The page's notice doesn't show up", within: 5)
        XCTAssertTrue(notice.waitForNonExistence(timeout: 10), "It stays")
    }

    func testGoesToTheThreadThatStartedThisOne() throws {
        #if os(iOS)
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom == .pad, "A wide page has it beside the messages")
        #else
            throw XCTSkip("A wide page has it beside the messages")
        #endif
        try launchConnected()
        listed("Speed up the search index").tap()
        let chip = app.buttons["Parent Fix the flaky checkout test"].firstMatch
        expect(chip, "The line above the box doesn't tell of it")
        chip.tap()
        let message = "The checkout test fails about one run in five. Find out why."
        expect(conversation.staticTexts[message].firstMatch, "It doesn't open")
    }

    func testBringsBackAnArchivedThread() async throws {
        try launchConnected()
        listed("Add a dark mode toggle").tap()
        expect(messageBox, "The thread didn't open")
        let place = try address("BB_SERVER") + "/stand-in/archive/thr_demo00000001"
        var request = URLRequest(url: try XCTUnwrap(URL(string: place)))
        request.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: request)

        let notice = app.staticTexts["Thread is archived"].firstMatch
        expect(notice, "Nothing says that it's archived")
        XCTAssertTrue(messageBox.waitForNonExistence(timeout: 5), "There's still a message box")
        app.buttons["Unarchive"].firstMatch.tap()
        expect(messageBox, "It doesn't come back")
        XCTAssertTrue(notice.waitForNonExistence(timeout: 5), "It still says so")
    }
}
