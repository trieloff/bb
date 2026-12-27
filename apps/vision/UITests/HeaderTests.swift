import XCTest

/// The picture over a thread, and what it opens to.
extension SmokeTests {
    private var picture: XCUIElement {
        app.descendants(matching: .any).matching(.init(format: "label ENDSWITH ' pictures'")).firstMatch
    }

    /// From the list, by when the covers are there.
    private func open(_ thread: DemoThread) throws {
        try begin()
        listed(thread.title).tap()
        expect(messageBox, "The thread didn't open")
        messageBox.rest()
    }

    func testOpensAndClosesTheHeaderOverAThread() throws {
        try open(.toggle)
        let message = conversation.staticTexts.firstMatch
        expect(message, "There are no messages")
        message.rest()
        let (words, box) = (message.frame, messageBox.frame)

        openHeader()
        expect(picture, "It has no pictures", within: 5)
        XCTAssertTrue(app.staticTexts["thread-facts"].firstMatch.label.contains("14 pictures"))
        app.buttons["Picture 3"].firstMatch.tap()
        let close = app.buttons["close-picture"].firstMatch
        expect(close, "It doesn't open large", within: 5)
        XCTAssertTrue(app.navigationBars.staticTexts["3 of 6"].firstMatch.exists, "It's another one")
        close.tap()
        XCTAssertTrue(close.goes(), "It stays open")
        XCTAssertTrue(threadHeader.exists, "The header went as well")
        closeHeader()
        expect(message, "The messages don't come back", within: 5)
        XCTAssertEqual(message.frame, words, "The text moved")
        XCTAssertEqual(messageBox.frame, box, "The message box moved")

        openHeader()
        threadHeader.swipeUp()
        XCTAssertTrue(threadHeader.goes(), "It doesn't go up")
    }

    /// The colour is the server's, and the person can always go back to it.
    func testChoosesACover() throws {
        try open(.toggle)
        openThreadActions()
        expect(menuItem("Cover…"), "The menu has no cover", within: 5)
        chooseMenuItem("Cover…")
        // The thread behind it has a picture and a colour of these names as well.
        let sheet = app.descendants(matching: .any)["cover-sheet"].firstMatch
        let teal = sheet.buttons["Teal"].firstMatch
        expect(teal, "There are no colours", within: 5)
        teal.tap()
        XCTAssertTrue(until { teal.isSelected }, "It isn't chosen")
        app.buttons["Automatic"].firstMatch.tap()
        XCTAssertTrue(until { !teal.isSelected }, "It can't be taken back")
        sheet.buttons["Picture 2"].firstMatch.tap()
        XCTAssertTrue(until { app.buttons["Automatic"].firstMatch.isEnabled }, "It isn't chosen")
        app.buttons["Done"].firstMatch.tap()
        expect(threadHeader, "The header went as well", within: 5)
    }

    /// Its last 14 days are the edge of the band, and never lie over what's first.
    func testShowsACoordinatorsDays() throws {
        try begin()
        choose("Coordinator", for: DemoThread.checkout.title)
        listed(DemoThread.checkout.title).tap()
        expect(messageBox, "The thread didn't open")
        let message = conversation.staticTexts.firstMatch
        expect(message, "There are no messages")
        let line = app.descendants(matching: .any)
            .matching(.init(format: "label BEGINSWITH 'Closed after '")).firstMatch
        expect(line, "There's no line under the band", within: 5)
        messageBox.rest()
        XCTAssertGreaterThan(message.frame.minY, line.frame.maxY - 14, "It lies over the text")
        openHeader()
        expect(app.descendants(matching: .any)["header-line"].firstMatch, "The header has no line")
        let snooze = app.buttons.matching(.init(format: "label BEGINSWITH 'Snooze'")).firstMatch
        XCTAssertTrue(snooze.exists, "It can't be snoozed")
    }

    /// A server without covers has the same header, with hills for pictures.
    func testHasAHeaderWithoutPictures() throws {
        try open(.search)
        openHeader()
        XCTAssertFalse(picture.exists, "It has pictures")
        XCTAssertTrue(app.buttons["Settle"].firstMatch.exists, "It can't be settled")
        try begin(in: .toggle, having: .none)
        openHeader()
        XCTAssertTrue(app.buttons["Archive"].firstMatch.exists, "It can't be archived")
        XCTAssertFalse(picture.exists, "It has pictures")
    }
}
