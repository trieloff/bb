import XCTest

/// Decides things on the card that the line in a thread's message box opens.
extension SmokeTests {
    private func button(_ title: String) -> XCUIElement { app.buttons[title].firstMatch }

    /// What the line in the message box says, which opens the card.
    private var strip: XCUIElement {
        app.descendants(matching: .any)["thread-strip"].firstMatch
    }

    /// It's a line with an answer in it, or only a sign.
    private func openStrip() {
        let words = strip.buttons.firstMatch
        (words.exists ? words : strip).tap()
    }

    /// What waits is answered in the Inbox, which leads back.
    func testGoesFromAThreadToItsCardAndBack() throws {
        try XCTSkipIf(hasPanel, "It unfolds in the thread")
        // The offer to take the answer back has the place of the thread's title.
        try begin(in: .toggle, undoTime: 1)
        expect(strip, "The thread doesn't show its card")
        openStrip()
        let teal = app.descendants(matching: .any)["answer-Teal"].firstMatch
        expect(teal, "The Inbox doesn't open at the card")
        teal.tap()
        let back = button("Back to Add a dark mode toggle")
        expect(back, "There's no way back")
        back.tap()
        expectThread("Add a dark mode toggle", "It doesn't lead back to the thread")
    }

    func testUnfoldsWhatAThreadWaitsFor() throws {
        try XCTSkipUnless(hasPanel, "It has a card in the Inbox")
        try begin(in: .toggle)
        let panel = app.descendants(matching: .any)["panel"].firstMatch
        let teal = app.descendants(matching: .any)["answer-Teal"].firstMatch
        expect(messageBox, "The thread doesn't open")
        expect(strip, "The thread doesn't say what it waits for")
        XCTAssertFalse(panel.exists, "It's unfolded before anyone asked for it")
        openStrip()
        expect(teal, "It doesn't unfold", within: 5)
        XCTAssertTrue(messageBox.exists, "It has the place of the message box")
        expectThread("Add a dark mode toggle", "It leaves the thread")
        app.buttons["fold"].firstMatch.tap()
        XCTAssertTrue(panel.goes(), "It doesn't fold again")

        openStrip()
        expect(teal, "It unfolds only once", within: 5)
        teal.tap()
        expect(app.buttons["undo-answer"].firstMatch, "It can't be taken back", within: 5)
        XCTAssertTrue(until { panel.exists && !teal.exists }, "It doesn't go on to the next one")
        startWriting()
        XCTAssertTrue(panel.goes(), "It takes the room of the conversation while one writes")
    }

    /// The Inbox leaves this card out, so it opens above the thread.
    func testDecidesOnTheThreadsCard() throws {
        try begin(in: .toggle, leavingItsCardOut: true)
        expect(strip, "The thread doesn't show its card")
        openStrip()
        expect(button("Reply…"), "The card doesn't open", within: 5)
        button("Reply…").tap()
        let answer = app.descendants(matching: .any)["decision-reply"].firstMatch
        expect(answer, "There's no way to write an answer", within: 5)
        answer.typeText("Orange")
        button("Send").tap()
        expect(app.staticTexts["Orange"].firstMatch, "The answer didn't count", within: 5)
        let picture = app.buttons["question-picture"].firstMatch
        reach(picture, in: app.collectionViews["decision-card"].firstMatch)
        XCTAssertTrue(until { picture.isEnabled }, "It doesn't show what a question is about")
        try keepPicture("question-card")
    }

    #if !os(visionOS)
        /// For a swipe in a popover on an iPad, where XCTest finds no part of an
        /// element in view. On Apple Vision Pro it would go to what's behind.
        private func drag(_ element: XCUIElement, from start: CGVector, to end: CGVector) {
            element.coordinate(withNormalizedOffset: start).press(
                forDuration: 0.05, thenDragTo: element.coordinate(withNormalizedOffset: end))
        }
    #endif
}
