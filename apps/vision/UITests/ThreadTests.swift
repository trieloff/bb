import XCTest

/// What a thread shows someone who comes back to it, and what they can do there
/// without leaving it.
extension SmokeTests {
    func testLeadsToWhatIsNew() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["mail", "news"]))
        let new = conversation.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH 'New since'")
        ).firstMatch
        expect(new, "Nothing says where the person left off")
        new.rest()
        XCTAssertLessThan(new.frame.minY, app.frame.midY, "The thread doesn't open there")

        let mail = conversation.buttons["mail"].firstMatch
        expect(mail, "The messages of the workers aren't together")
        XCTAssertTrue(mail.label.hasPrefix("3 messages from"), mail.label)
        let letter = conversation.buttons.matching(
            NSPredicate(format: "label CONTAINS 'Check the tax rates'")
        ).firstMatch
        XCTAssertFalse(letter.exists, "They are open already")
        mail.tap()
        expect(letter, "They don't open", within: 5)
    }

    func testShowsAPageInAMessage() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["page"]))
        let pages = conversation.otherElements.matching(identifier: "agent-page")
        expect(pages.firstMatch, "The page isn't there")
        let heading = app.webViews.staticTexts["Contrast before and after"].firstMatch
        expect(heading, "The page doesn't show")
        expect(
            conversation.staticTexts["report.md"].firstMatch, "The file it names doesn't show")
        app.buttons["open-large"].firstMatch.tap()
        let close = app.buttons["Close"].firstMatch
        expect(close, "It doesn't open large", within: 5)
        close.tap()
        XCTAssertTrue(close.goes(), "It stays large")
    }

    func testQuotesAnAnswer() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["news"]))
        let answer = conversation.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH 'One thing is left for you'")
        ).firstMatch
        expect(answer, "The answer is missing")
        answer.rest()
        answer.press(forDuration: 0.8)
        expect(menuItem("Quote"), "The answer has no menu", within: 5)
        chooseMenuItem("Quote")
        XCTAssertTrue(
            until { (messageBox.value as? String)?.contains("> One thing is left") == true },
            "It isn't in the message box: \(messageBox.value ?? "")")
    }

    func testAnswersInTheStrip() throws {
        try begin(in: .toggle)
        let answer = app.buttons["strip-answer"].firstMatch
        expect(answer, "There's no answer above the message box")
        XCTAssertEqual(answer.label, "Teal")
        answer.tap()
        let undo = app.buttons["undo-answer"].firstMatch
        expect(undo, "It can't be taken back", within: 5)
        undo.tap()
        expect(answer, "The question doesn't come back", within: 5)
        XCTAssertEqual(answer.label, "Teal")
    }

    func testAsksBeforeItMerges() throws {
        #if os(iOS)
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom != .pad, "A phone's page doesn't have it")
            XCUIDevice.shared.orientation = .landscapeLeft
            addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        #endif
        try begin(in: .checkout, waitingWith: Pending())
        expect(messageBox, "The thread didn't open")
        #if os(iOS)
            app.buttons["Thread context"].firstMatch.tap()
        #endif
        let merge = app.buttons["merge-231"].firstMatch
        expect(merge, "The pull request isn't in the details", within: 10)
        merge.tap()
        let squash = app.buttons["Squash merge"].firstMatch
        expect(squash, "It doesn't ask", within: 5)
        XCTAssertFalse(try heard().contains("squash"), "It merged already")
        squash.tap()
        XCTAssertTrue(until { (try? heard().contains("squash")) == true }, "It doesn't merge")
        XCTAssertTrue(merge.goes(within: 10), "It can be merged again")
    }
}
