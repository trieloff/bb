import XCTest

/// With a connection that's slow or gone, or a page of bb's that doesn't load.
extension SmokeTests {
    private func reads(of thread: DemoThread) -> String { "/threads/\(thread.id)($|/timeline)" }

    /// It's empty until the server answers, and then it's there by itself. The server fails from
    /// the start: a list beside the thread has it read ahead, and what's been read stays.
    func testOpensAThreadOnceTheServerAnswers() throws {
        try begin(failing: [Failure(path: reads(of: .toggle), status: 500)])
        listed(DemoThread.toggle.title).tap()
        expectThread(DemoThread.toggle.title, "It doesn't open")
        let message = conversation.staticTexts.firstMatch
        XCTAssertFalse(until(within: 1) { message.exists }, "The server answers")
        try recover()
        expect(message, "The thread stays empty", within: 15)
        expect(messageBox, "Nothing can be written")
    }

    /// From the start as well.
    func testSaysThatAThreadIsGone() throws {
        try begin(failing: [Failure(path: reads(of: .toggle), status: 404)])
        listed(DemoThread.toggle.title).tap()
        expect(app.staticTexts["Thread is gone"].firstMatch, "Nothing says so")
        XCTAssertTrue(messageBox.goes(), "One could still write to it")
    }

    /// The menu comes from the page. Without one there's the menu of the lists.
    func testHasTheThreadsMenuWithoutThePage() throws {
        let page = Failure(path: "^/(?!api|assets)", status: 500, isForPage: true)
        try begin(in: .toggle, failing: [page])
        expect(conversation.staticTexts.firstMatch, "The thread doesn't open")
        openHeader()
        pressThreadActions()
        expect(menuItem("Rename…"), "There's no menu", within: 5)
        chooseMenuItem("Rename…")
        let name = app.alerts.textFields.firstMatch
        expect(name, "It can't be renamed", within: 5)
        app.alerts.buttons["Cancel"].firstMatch.tap()
    }

    #if os(iOS)
        /// Beside the thread, the list still had it as unread for up to ten seconds.
        func testMarksAThreadAsReadBesideIt() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "The list isn't beside the thread.")
            XCUIDevice.shared.orientation = .landscapeLeft
            defer { XCUIDevice.shared.orientation = .portrait }
            try begin(at: "Work", inACrowd: true)
            let title = "Fix the login redirect"
            _ = listed(title)
            XCTAssertTrue(says("Unread", title), "It isn't unread")
            thread(title).tap()
            expect(conversation.staticTexts.firstMatch, "It doesn't open")
            _ = try ask("read/thr_fix_the_login_redirect", Data())
            XCTAssertTrue(stopsSaying("Unread", title, atMost: 3), "It's unread for a while")
        }
    #endif
}
