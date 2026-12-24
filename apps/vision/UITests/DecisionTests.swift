import XCTest

/// Decides things as the stand-in server's Decisions plugin lists them. The
/// server remembers, so no test counts on what another one decides, and those
/// that count on all of it have it start over.
extension SmokeTests {
    private func button(_ title: String) -> XCUIElement { app.buttons[title].firstMatch }

    private var inbox: XCUIElement { app.collectionViews["decision-inbox"].firstMatch }

    /// The same in a wide window, with what's selected in it beside it.
    private var queue: XCUIElement { app.collectionViews["decision-queue"].firstMatch }
    private var detail: XCUIElement { app.collectionViews["decision-detail"].firstMatch }

    /// Has the stand-in server begin again, or make another change.
    private func change(_ name: String = "") throws -> URLRequest {
        let place = try address("BB_SERVER") + "/stand-in/decisions" + name
        var request = URLRequest(url: try XCTUnwrap(URL(string: place)))
        request.httpMethod = "POST"
        return request
    }

    private func startOver() async throws {
        _ = try await URLSession.shared.data(for: change())
    }

    /// Scrolls the inbox down to an entry's button.
    private func waiting(_ title: String) -> XCUIElement {
        let button = button(title)
        for _ in 0..<8 where !(button.exists && button.isHittable) {
            inbox.swipeUp(velocity: .slow)
        }
        expect(button, "The inbox has no “\(title)”", within: 5)
        return button
    }

    private func openInbox(as list: XCUIElement) throws {
        try launchConnected()
        let row = app.staticTexts["Decisions"].firstMatch
        expect(row, "The list has no inbox")
        row.tap()
        expect(list, "The inbox doesn't open")
    }

    func testDecidesInAWideWindow() async throws {
        #if os(iOS)
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom != .pad, "There's no room for both")
            XCUIDevice.shared.orientation = .landscapeLeft
            defer { XCUIDevice.shared.orientation = .portrait }
        #endif
        try await startOver()
        try openInbox(as: queue)
        expect(detail.staticTexts["Upgrade the iOS build"].firstMatch, "It doesn't begin with one")

        // Each makes way for the next.
        button("Dismiss").tap()
        expect(button("Yes, by handle"), "It doesn't go on to the next one", within: 5)
        button("Yes, by handle").tap()
        expect(button("Send answers"), "It doesn't go on to the questions", within: 5)

        // An answer is written with the question still in view.
        button("Free").tap()
        button("Reply…").tap()
        let answer = app.descendants(matching: .any)["decision-reply"].firstMatch
        expect(answer, "There's no way to write an answer", within: 5)
        answer.typeText("On Tuesday")
        XCTAssertTrue(button("Free").isHittable, "Writing covers what it's about")
        button("Send").tap()
        expect(detail.staticTexts["On Tuesday"].firstMatch, "The answer didn't count", within: 5)
        button("Send answers").tap()
        expect(
            detail.staticTexts["The toggle works in all browsers. Two choices are left."].firstMatch,
            "It doesn't go on to the cards", within: 5)
        button("Open thread").tap()
        expectThread("Add a dark mode toggle", "The thread didn't open")
        #if os(iOS)
            app.buttons["BackButton"].firstMatch.tap()
            expect(
                detail.staticTexts["Add a dark mode toggle"].firstMatch, "It lost its place",
                within: 5)
        #else
            app.staticTexts["Decisions"].firstMatch.tap()
        #endif
        expect(queue, "The inbox doesn't come back", within: 5)

        // What the agent wrote is there in full, and the thread stays unread.
        let docs = queue.cells.containing(
            NSPredicate(format: "label CONTAINS 'Write onboarding docs'")
        ).firstMatch
        for _ in 0..<4 where !(docs.exists && docs.isHittable) { queue.swipeUp(velocity: .slow) }
        docs.tap()
        let word = "Inviting a team has a page of its own."
        expect(
            detail.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", word)).firstMatch,
            "The answer isn't there in full", within: 5)
        XCTAssertTrue(docs.exists, "Looking at it was enough to read it off")
    }

    func testDecidesInTheInbox() async throws {
        #if os(visionOS)
            throw XCTSkip("Its window is wide")
        #endif
        try await startOver()
        try openInbox(as: inbox)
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
        #if os(visionOS)
            throw XCTSkip("Its window is wide")
        #endif
        try openInbox(as: inbox)
        let title = inbox.staticTexts["Add a dark mode toggle"].firstMatch
        for _ in 0..<4 where !(title.exists && title.isHittable) {
            inbox.swipeUp(velocity: .slow)
        }
        title.tap()
        expect(threadActions, "The thread didn't open")
        app.buttons["BackButton"].firstMatch.tap()
        expect(inbox, "Going back doesn't lead to the inbox", within: 5)
    }

    func testListsDecisionsWhereANewThreadStarts() throws {
        #if os(iOS)
            let isDocked = UIDevice.current.userInterfaceIdiom == .phone
            // Upright, there's as little room for the page beside the threads.
            if !isDocked { XCUIDevice.shared.orientation = .landscapeLeft }
            defer { if !isDocked { XCUIDevice.shared.orientation = .portrait } }
        #else
            let isDocked = false
        #endif
        try launchConnected()
        expect(threads.cells.firstMatch, "The native list didn't load")
        app.buttons["New thread"].firstMatch.tap()
        expect(messageBox, "There's nowhere to write")
        expect(inbox, "The decisions aren't beside it")
        if isDocked {
            XCTAssertLessThan(inbox.frame.maxY, messageBox.frame.minY)
        } else {
            XCTAssertGreaterThan(inbox.frame.minY, messageBox.frame.maxY)
        }
        let project = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Project'")
        ).firstMatch
        XCTAssertTrue(project.isHittable, "The project can't be chosen")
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

    /// Its coordinator counts the question all the same, and the tray shows it.
    func testShowsTheCardOfASnoozedThread() async throws {
        try await startOver()
        let isLeftOut = try change("/thr_demo00000001/leave-out")
        _ = try await URLSession.shared.data(for: isLeftOut)
        let restored = try change()
        addTeardownBlock { _ = try await URLSession.shared.data(for: restored) }
        try launchConnected()
        listed("Add a dark mode toggle").tap()
        expect(button("thread-decision"), "The thread doesn't show its card")
        button("thread-decision").tap()
        expect(button("Teal"), "The card doesn't open", within: 5)
        button("Teal").tap()
        XCTAssertTrue(button("Pink").waitForNonExistence(timeout: 5), "The answer didn't count")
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
            #if os(visionOS)
                card.swipeUp(velocity: .slow)
            #else
                drag(card, from: CGVector(dx: 0.5, dy: 0.7), to: CGVector(dx: 0.5, dy: 0.3))
            #endif
        }
        done.tap()
        let isDone = expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: done)
        wait(for: [isDone], timeout: 5)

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
