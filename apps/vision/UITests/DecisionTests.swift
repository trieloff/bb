import XCTest

/// Decides things as the stand-in server's Decisions plugin lists them. The
/// server remembers, so no test counts on what another one decides.
extension SmokeTests {
    private func button(_ title: String) -> XCUIElement { app.buttons[title].firstMatch }

    private var inbox: XCUIElement { app.collectionViews["decision-inbox"].firstMatch }

    /// Scrolls the inbox down to an entry's button.
    private func waiting(_ title: String) -> XCUIElement {
        let button = button(title)
        for _ in 0..<8 where !(button.exists && button.isHittable) {
            inbox.swipeUp(velocity: .slow)
        }
        expect(button, "The inbox has no “\(title)”", within: 5)
        return button
    }

    private func openInbox() throws {
        try launchConnected()
        let row = app.staticTexts["Decisions"].firstMatch
        expect(row, "The list has no inbox")
        row.tap()
        expect(inbox, "The inbox doesn't open")
    }

    func testDecidesInTheInbox() throws {
        try openInbox()
        expect(button("Retry"), "The inbox doesn't list what failed")
        button("Retry").tap()
        expect(
            app.staticTexts["The usage limit still holds."].firstMatch,
            "Failing to retry isn't explained", within: 5)
        button("Dismiss").tap()
        XCTAssertTrue(button("Retry").waitForNonExistence(timeout: 5), "It's still listed")

        // One question goes with a tap, two only once both have an answer.
        button("Yes, by handle").tap()
        XCTAssertTrue(
            button("Yes, by handle").waitForNonExistence(timeout: 5), "It's still asked")
        let send = waiting("Send answers")
        button("Free").tap()
        button("Team").tap()
        XCTAssertFalse(send.isEnabled, "It would send half the answers")
        button("At the weekend").tap()
        XCTAssertTrue(send.isEnabled)
        send.tap()
        XCTAssertTrue(send.waitForNonExistence(timeout: 5), "The questions are still asked")

        waiting("Run").tap()
        expect(app.staticTexts["Sent"].firstMatch, "The next step didn't start", within: 5)
        waiting("Ask once more first").tap()
        XCTAssertTrue(
            button("Leave them").waitForNonExistence(timeout: 5), "The answer didn't count")

        let summary = "The triage plan for the open issues needs two answers."
        let card = inbox.staticTexts[summary].firstMatch
        for _ in 0..<2 where !card.isHittable { inbox.swipeDown(velocity: .slow) }
        card.swipeLeft()
        expect(button("Clear card"), "A swipe doesn't offer to clear the card", within: 5)
        button("Clear card").tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "The card is still there")
    }

    func testOpensAThreadFromTheInbox() throws {
        try openInbox()
        let title = inbox.staticTexts["Add a dark mode toggle"].firstMatch
        for _ in 0..<4 where !(title.exists && title.isHittable) {
            inbox.swipeUp(velocity: .slow)
        }
        title.tap()
        #if !os(visionOS)
            expect(threadActions, "The thread didn't open")
            app.buttons["BackButton"].firstMatch.tap()
            expect(inbox, "Going back doesn't lead to the inbox", within: 5)
        #endif
    }

    func testListsDecisionsWhereANewThreadStarts() throws {
        #if os(iOS)
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom != .pad, "A phone's page has none there")
            // Upright, there's as little room for the page beside the threads.
            XCUIDevice.shared.orientation = .landscapeLeft
            defer { XCUIDevice.shared.orientation = .portrait }
        #endif
        try launchConnected()
        expect(threads.cells.firstMatch, "The native list didn't load")
        app.buttons["New thread"].firstMatch.tap()
        expect(messageBox, "There's nowhere to write")
        expect(inbox, "The decisions aren't below it")
        XCTAssertGreaterThan(inbox.frame.minY, messageBox.frame.maxY)
        XCTAssertFalse(app.staticTexts["The page's own list"].exists, "The page has its own, too")
        let title = inbox.staticTexts["Add a dark mode toggle"].firstMatch
        for _ in 0..<4 where !(title.exists && title.isHittable) {
            inbox.swipeUp(velocity: .slow)
        }
        title.tap()
        expect(app.navigationBars["Add a dark mode toggle"].firstMatch, "It doesn't open")
        XCTAssertTrue(inbox.waitForNonExistence(timeout: 5), "The decisions stay")
    }

    func testDecidesOnTheThreadsCard() throws {
        try launchConnected()
        listed("Add a dark mode toggle").tap()
        let card = app.buttons["thread-decision"].firstMatch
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

    func testHandsBackALooseEnd() throws {
        try launchConnected()
        listed("Add a dark mode toggle").tap()
        expect(button("thread-decision"), "The thread doesn't show its card")
        button("thread-decision").tap()
        let card = app.collectionViews["decision-card"].firstMatch
        expect(card, "The card doesn't open", within: 5)
        let done = card.switches["Done: Tell the support team"].firstMatch
        for _ in 0..<8 where !(done.exists && done.isHittable) {
            drag(card, from: CGVector(dx: 0.5, dy: 0.7), to: CGVector(dx: 0.5, dy: 0.3))
        }
        done.tap()
        let isDone = expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: done)
        wait(for: [isDone], timeout: 5)

        XCTAssertFalse(button("Hand back").exists, "It takes no swipe to hand something back")
        let row = card.staticTexts["Check the contrast of the chart labels by eye"].firstMatch
        drag(row, from: CGVector(dx: 0.9, dy: 0.5), to: CGVector(dx: 0.2, dy: 0.5))
        expect(button("Hand back"), "A swipe doesn't offer it", within: 5)
        button("Hand back").tap()
        expect(card.staticTexts["Handed back"].firstMatch, "It isn't handed back", within: 5)

        button("Clear card").tap()
        expect(app.alerts["Clear this card?"].firstMatch, "It clears without asking", within: 5)
        app.alerts.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(card.exists, "It's cleared all the same")
    }

    /// For a swipe in a popover, where XCTest finds no part of an element in view.
    private func drag(_ element: XCUIElement, from start: CGVector, to end: CGVector) {
        element.coordinate(withNormalizedOffset: start).press(
            forDuration: 0.05, thenDragTo: element.coordinate(withNormalizedOffset: end))
    }
}
