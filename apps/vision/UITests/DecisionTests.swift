import XCTest

/// Decides things on the card that a thread's strip above its message box opens.
extension SmokeTests {
    private func button(_ title: String) -> XCUIElement { app.buttons[title].firstMatch }

    /// What the strip above the message box says, which opens the card.
    private var strip: XCUIElement {
        app.descendants(matching: .any)["thread-strip"].firstMatch.buttons.firstMatch
    }

    /// What waits is answered in the Inbox, which leads back.
    func testGoesFromAThreadToItsCardAndBack() throws {
        try begin(in: .toggle)
        expect(strip, "The thread doesn't show its card")
        strip.tap()
        let teal = app.descendants(matching: .any)["answer-Teal"].firstMatch
        expect(teal, "The Inbox doesn't open at the card")
        teal.tap()
        let back = button("Back to Add a dark mode toggle")
        expect(back, "There's no way back")
        back.tap()
        expectThread("Add a dark mode toggle", "It doesn't lead back to the thread")
    }

    /// The Inbox leaves this card out, so it opens above the thread.
    func testDecidesOnTheThreadsCard() throws {
        try begin(in: .toggle, leavingItsCardOut: true)
        let card = strip
        expect(card, "The thread doesn't show its card")
        card.tap()
        expect(button("Reply…"), "The card doesn't open", within: 5)
        button("Reply…").tap()
        let answer = app.descendants(matching: .any)["decision-reply"].firstMatch
        expect(answer, "There's no way to write an answer", within: 5)
        answer.typeText("Orange")
        button("Send").tap()
        expect(app.staticTexts["Orange"].firstMatch, "The answer didn't count", within: 5)
    }

    /// Its coordinator counts the question all the same, and the tray shows it.
    func testShowsTheCardOfASnoozedThread() throws {
        try begin(in: .toggle, leavingItsCardOut: true)
        expect(strip, "The thread doesn't show its card")
        strip.tap()
        expect(button("Teal"), "The card doesn't open", within: 5)
        button("Teal").tap()
        XCTAssertTrue(button("Pink").goes(), "The answer didn't count")
    }

    func testHandsBackALooseEnd() throws {
        try begin(in: .toggle, leavingItsCardOut: true)
        expect(strip, "The thread doesn't show its card")
        strip.tap()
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
