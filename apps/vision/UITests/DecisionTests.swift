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

    /// It has to be brought back first.
    func testFoldsWhatWaitsInAnArchivedThread() throws {
        try XCTSkipUnless(hasPanel, "It has a card in the Inbox")
        try begin(in: .toggle)
        let panel = app.descendants(matching: .any)["panel"].firstMatch
        expect(strip, "The thread doesn't say what it waits for")
        openStrip()
        expect(panel, "It doesn't unfold", within: 5)
        _ = try ask("archive/\(DemoThread.toggle.id)", Data())
        XCTAssertTrue(panel.goes(within: 10), "It stays in front")
        expect(app.staticTexts["Thread is archived"].firstMatch, "Nothing says that it's archived", within: 5)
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

    /// Its coordinator counts the question all the same, and the tray shows it.
    func testShowsTheCardOfASnoozedThread() throws {
        try begin(in: .toggle, leavingItsCardOut: true)
        expect(strip, "The thread doesn't show its card")
        openStrip()
        expect(button("Teal"), "The card doesn't open", within: 5)
        button("Teal").tap()
        XCTAssertTrue(button("Pink").goes(), "The answer didn't count")
    }

    func testHandsBackALooseEnd() throws {
        try begin(in: .toggle, leavingItsCardOut: true)
        expect(strip, "The thread doesn't show its card")
        openStrip()
        let card = app.collectionViews["decision-card"].firstMatch
        expect(card, "The card doesn't open", within: 5)
        let done = card.switches["Done: Tell the support team"].firstMatch
        reach(done, in: card)
        done.tap()
        XCTAssertTrue(until { done.value as? String == "1" }, "It isn't ticked off")

        XCTAssertFalse(button("Hand back").exists, "It takes no swipe to hand something back")
        let row = card.staticTexts["Check the contrast of the chart labels by eye"].firstMatch
        #if os(visionOS)
            row.swipeLeft()
        #else
            drag(row, from: CGVector(dx: 0.9, dy: 0.5), to: CGVector(dx: 0.2, dy: 0.5))
        #endif
        expect(button("Hand back"), "A swipe doesn't offer it", within: 5)
        button("Hand back").tap()
        expect(card.staticTexts["Handed back"].firstMatch, "It isn't handed back", within: 5)

        button("Clear card").tap()
        expect(app.alerts["Clear this card?"].firstMatch, "It clears without asking", within: 5)
        app.alerts.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(card.exists, "It's cleared all the same")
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
