import XCTest

/// Reads a thread's messages in the app's own view of them.
extension SmokeTests {
    private func open(_ thread: DemoThread) throws {
        try begin(in: thread)
        expect(conversation, "The app doesn't show the messages")
    }

    /// Brings something further up out from under the bar.
    private func reveal(_ element: XCUIElement) {
        // It has no place yet while the conversation is laid out.
        _ = until { !element.frame.isEmpty }
        for _ in 0..<4 where element.frame.minY < app.frame.minY + 130 {
            scroll(conversation, down: false)
        }
        element.rest()
    }

    func testOpensWhatTheAgentDid() throws {
        try open(.toggle)
        let step = conversation.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "rg -n 'theme' src")
        ).firstMatch
        expect(step, "The conversation has no command")
        let output = conversation.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "applyPalette(readTheme())")
        ).firstMatch
        XCTAssertFalse(output.exists)
        reveal(step)
        let place = step.frame.minY
        step.tap()
        expect(output, "The command doesn't open", within: 5)
        step.rest()
        XCTAssertEqual(step.frame.minY, place, accuracy: 2, "It moved away when it opened")
        step.tap()
        XCTAssertTrue(output.goes(), "The command doesn't close")
    }

    func testOffersWhatToDoWithAMessage() throws {
        try open(.toggle)
        let message = conversation.staticTexts["Add a dark mode toggle to the settings screen."]
        expect(message.firstMatch, "The person's message is missing")
        reveal(message.firstMatch)
        message.firstMatch.press(forDuration: 0.8)
        expect(menuItem("Copy"), "The message has no menu", within: 5)
        chooseMenuItem("Select text…")
        let text = app.textViews.matching(
            NSPredicate(format: "value == %@", "Add a dark mode toggle to the settings screen.")
        ).firstMatch
        expect(text, "The text can't be selected", within: 5)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(text.goes())
    }

    func testTapsALinkToAThread() throws {
        try open(.search)
        startWriting()
        let address = try address("BB_SERVER") + "/projects/proj_demo00000001/threads/thr_demo00000002"
        app.typeText(address)
        app.buttons["send-message"].firstMatch.tap()
        let link = conversation.staticTexts[address].firstMatch
        expect(link, "The message wasn't sent")
        // The answer moves it.
        expect(
            conversation.staticTexts.matching(
                NSPredicate(format: "label CONTAINS %@", "scripted answer")
            ).firstMatch, "There's no answer")
        reveal(link)
        // In its first line, not between two.
        link.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.2)).tap()
        expect(
            conversation.staticTexts["The checkout test fails about one run in five. Find out why."].firstMatch,
            "The link doesn't open the thread")
    }
}
