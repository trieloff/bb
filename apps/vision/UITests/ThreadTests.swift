import XCTest

/// What a thread shows someone who comes back to it, and what they can do there
/// without leaving it.
extension SmokeTests {
    /// It comes to the front for what only it can show. There for nothing, it takes the
    /// touches that are meant for the system's own views, and nobody sees why.
    func testLeavesThePageBehindAThread() throws {
        let page = app.descendants(matching: .any)["page-in-front"].firstMatch
        for thread in [DemoThread.checkout, .toggle] {
            try begin(in: thread)
            expect(messageBox, "The thread didn't open")
            openHeader()
            XCTAssertTrue(until(within: 10) { threadActions.isEnabled }, "The page doesn't load")
            closeHeader()
            XCTAssertTrue(page.goes(), "bb's page lies over “\(thread.title)” for nothing")
            XCTAssertFalse(page.comes(within: 1), "bb's page comes back over “\(thread.title)”")
        }

        try change(.toggle, to: Pending(asks: ["form"]))
        expect(page, "A form that only the page has doesn't bring it to the front")
    }

    func testLeadsToWhatIsNew() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["mail", "pull", "news"]))
        let new = conversation.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH 'New since'")
        ).firstMatch
        expect(new, "Nothing says where the person left off")
        new.rest()
        XCTAssertGreaterThan(
            new.frame.minY, app.navigationBars.firstMatch.frame.maxY, "It lies behind the bar")
        // It's at the top unless the rest doesn't fill the page.
        XCTAssertTrue(
            new.frame.minY < app.frame.midY
                || conversation.staticTexts.matching(
                    NSPredicate(format: "label BEGINSWITH 'One thing is left for you'")
                ).firstMatch.isHittable, "The thread doesn't open there")

        let mail = conversation.descendants(matching: .any).matching(identifier: "mail").firstMatch
        expect(mail, "The messages of the workers aren't together")
        XCTAssertEqual(mail.label, "4 messages")
        let letter = mail.buttons["letter-card"].firstMatch
        letter.rest()
        letter.tap()
        let sheet = app.descendants(matching: .any)["letter-sheet"].firstMatch
        expect(sheet, "It doesn't open")
        expect(
            sheet.staticTexts.matching(NSPredicate(format: "label CONTAINS 'All 214 of them'")).firstMatch,
            "Not all of it is there", within: 5)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(sheet.goes(), "It stays open")
    }

    /// The words came in a narrow column that grew. Only `--animated` shows all of that.
    func testHasItsWidthFromTheFirstFrame() throws {
        try begin(at: "Search")
        for (index, title) in [DemoThread.toggle.title, DemoThread.checkout.title].enumerated() {
            listed(title).tap()
            expect(conversation, "\(title) doesn't open")
            var widths: [[Double]] = []
            XCTAssertTrue(
                try until {
                    widths = try JSONDecoder().decode([[Double]].self, from: ask("widths"))
                    return widths.count > index
                }, "\(title) has no messages")
            XCTAssertEqual(widths.last?.count, 1, "The column changes as \(title) opens: \(widths)")
            XCTAssertGreaterThan(widths.last?.first ?? 0, 250)
            let back = app.buttons["BackButton"].firstMatch
            if back.exists { back.tap() }
        }
    }

    func testBeginsWhereThePersonLeftOff() throws {
        for _ in 0..<2 {
            try begin(in: .toggle, waitingWith: Pending(rows: ["looks-threads", "news", "looks-mentions"]))
            let new = conversation.staticTexts.matching(
                NSPredicate(format: "label BEGINSWITH 'New since'")
            ).firstMatch
            expect(new, "Nothing says where the person left off")
            new.rest()
            let place = new.frame.minY - app.navigationBars.firstMatch.frame.maxY
            // In a large window the rest may not fill the page.
            let isAtEnd = !app.buttons["Go to the latest message"].firstMatch.exists
            XCTAssertTrue(place > 0 && (place < 60 || isAtEnd), "It's \(place) points below the bar")
        }
    }

    func testTellsWhatNobodyTyped() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["snooze", "callback", "news"]))
        let letter = conversation.descendants(matching: .any).matching(identifier: "letter").firstMatch
        reach(letter, in: conversation, down: false)
        XCTAssertTrue(letter.staticTexts["Callback"].firstMatch.exists, "It doesn't say what sent it")
        XCTAssertTrue(
            letter.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'The nightly run'")).firstMatch.exists,
            "It doesn't say what it's about")
        let snooze = conversation.buttons.matching(NSPredicate(format: "label == 'Snooze ended'")).firstMatch
        reach(snooze, in: conversation, down: false)
        snooze.rest()
        snooze.tap()
        XCTAssertTrue(until(within: 5) { snooze.value as? String == "Expanded" }, "It doesn't open")
    }

    /// Its card has it, right below what changed.
    func testSaysAPullRequestsTitleOnce() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["pull", "news"]))
        let letter = conversation.descendants(matching: .any).matching(identifier: "letter").firstMatch
        reach(letter, in: conversation, down: false)
        let card = conversation.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'link-card' AND label CONTAINS 'Add a dark theme'")
        ).firstMatch
        XCTAssertTrue(until(within: 20) { card.exists }, "The card doesn't say what it's called")
        let said = { (words: String) in
            letter.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.exists
        }
        XCTAssertTrue(said("checks FAILURE"), "It doesn't say what changed")
        XCTAssertFalse(said("Add a dark theme"), "It says the title as well")
    }

    func testSaysInAFewWordsWhatWentWrong() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["fault"]))
        let fault = conversation.buttons.matching(identifier: "fault").firstMatch
        expect(fault, "The error isn't there")
        XCTAssertEqual(fault.label, "Monthly quota used up")
        let whole = conversation.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Request ID'")).firstMatch
        XCTAssertFalse(whole.exists, "It says more than that")
        fault.rest()
        fault.tap()
        expect(whole, "All of it can't be read", within: 5)
        // It opens downwards, and is at the end of the thread.
        let box = app.descendants(matching: .any)["box"].firstMatch
        XCTAssertTrue(
            until(within: 5) { whole.frame.maxY <= box.frame.minY }, "It's behind the message box")
        fault.rest()
        fault.tap()
        XCTAssertTrue(whole.goes(), "It stays open")
    }

    func testShowsAPageInAMessage() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["page"]))
        let pages = conversation.otherElements.matching(identifier: "agent-page")
        expect(pages.firstMatch, "The page isn't there")
        let heading = app.webViews.staticTexts["Contrast before and after"].firstMatch
        expect(heading, "The page doesn't show")
        // It loads once it's in view.
        let report = conversation.staticTexts["report.md"].firstMatch
        if !report.waitForExistence(timeout: 2) { conversation.swipeUp() }
        expect(report, "The file it names doesn't show")
        if !app.buttons["open-large"].firstMatch.isHittable { conversation.swipeDown() }
        app.buttons["open-large"].firstMatch.tap()
        let large = app.descendants(matching: .any)["large-page"].firstMatch
        expect(large.webViews.staticTexts["Contrast before and after"].firstMatch, "It doesn't open large")
        let close = app.buttons["Close"].firstMatch
        close.tap()
        XCTAssertTrue(close.goes(), "It stays large")
    }

    func testRepliesToAMessage() throws {
        try begin(in: .search, waitingWith: Pending(rows: ["news"]))
        let answer = conversation.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH 'One thing is left for you'")
        ).firstMatch
        expect(answer, "The answer is missing")
        answer.rest()
        answer.press(forDuration: 0.8)
        expect(menuItem("Reply"), "The answer has no menu", within: 5)
        chooseMenuItem("Reply")
        let quote = app.descendants(matching: .any).matching(
            NSPredicate(
                format: "label BEGINSWITH 'Quote:' AND label CONTAINS 'One thing is left'")
        ).firstMatch
        expect(quote, "It isn't in the message box", within: 5)
    }

    func testSendsAMessageToAnotherThread() throws {
        try passOnAnswer()
        // The server only tells of what waits.
        try change(.checkout, to: Pending(isBusy: true))
        let field = app.searchFields["Threads"].firstMatch
        // On Apple Vision Pro it's behind a button.
        let search = app.navigationBars["Send to thread"].buttons["Search"].firstMatch
        _ = until { field.exists || search.exists }
        if !field.exists, search.exists { search.tap() }
        expect(field, "There's no field to search in")
        field.tap()
        field.typeText("flaky checkout\n")
        let other = app.buttons.matching(identifier: "sharing-thread")
            .matching(NSPredicate(format: "label CONTAINS %@", DemoThread.checkout.title)).firstMatch
        expect(other, "The other thread can't be chosen")
        other.tap()
        let send = app.buttons["sharing-send"].firstMatch
        send.tap()
        XCTAssertTrue(send.goes(), "It isn't sent")
        let heard = try heard()
        XCTAssertTrue(heard.contains("From @thread:\(DemoThread.search.id)"), heard)
        XCTAssertTrue(heard.contains("queue-if-active"), heard)
    }

    #if os(iOS)
        /// The way there from any other app.
        func testSharesThroughTheSystem() throws {
            try passOnAnswer(with: "Share…")
            let own = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'DoubbleV'")).firstMatch
            expect(own, "The app isn't in the share sheet", within: 20)
            own.tap()
            let new = app.buttons["sharing-new-thread"].firstMatch
            expect(new, "The share sheet doesn't list where it can go", within: 20)
            new.tap()
            let send = app.buttons["sharing-send"].firstMatch
            send.tap()
            XCTAssertTrue(send.goes(), "It isn't sent")
            let heard = try heard()
            XCTAssertTrue(heard.contains("\"began\":\"The dark theme is on every page now"), heard)
        }
    #endif

    func testBeginsAThreadWithAMessage() throws {
        try passOnAnswer()
        let new = app.buttons["sharing-new-thread"].firstMatch
        expect(new, "There's no new thread to choose")
        new.tap()
        let send = app.buttons["sharing-send"].firstMatch
        send.tap()
        XCTAssertTrue(send.goes(), "It isn't sent")
        let heard = try heard()
        XCTAssertTrue(heard.contains("From @thread:\(DemoThread.search.id)"), heard)
        XCTAssertTrue(heard.contains("> One thing is left for you"), heard)
    }

    private func passOnAnswer(with item: String = "Send to thread…") throws {
        try begin(in: .search, waitingWith: Pending(rows: ["news"]))
        let answer = conversation.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH 'One thing is left for you'")
        ).firstMatch
        expect(answer, "The answer is missing")
        answer.rest()
        answer.press(forDuration: 0.8)
        expect(menuItem(item), "It can't be sent on", within: 5)
        chooseMenuItem(item)
    }

    func testStopsTheAgent() throws {
        try begin(in: .search, waitingWith: Pending(work: ["running", "todos"], isBusy: true))
        let step = app.descendants(matching: .any)["working"].firstMatch
        expect(step, "Nothing says what the agent is at")
        XCTAssertTrue(step.label.hasPrefix("Running checkout tests"), step.label)
        let stop = app.buttons["send-message"].firstMatch
        XCTAssertTrue(until(within: 20) { stop.exists && stop.label.hasPrefix("Stop") }, "The box can't stop it")
        stop.tap()
        XCTAssertTrue(step.goes(), "It still runs")
        XCTAssertTrue(try heard().contains("\"stop\":"), "It wasn't stopped")
    }

    func testAnswersInTheStrip() throws {
        try begin(in: .toggle)
        let answer = app.buttons["strip-answer"].firstMatch
        expect(answer, "There's no answer in the message box")
        XCTAssertEqual(answer.label, "Teal")
        answer.tap()
        let undo = app.buttons["undo-answer"].firstMatch
        expect(undo, "It can't be taken back", within: 5)
        undo.tap()
        expect(answer, "The question doesn't come back", within: 5)
        XCTAssertEqual(answer.label, "Teal")
    }

    func testAsksBeforeItMerges() throws {
        layDown()
        try begin(in: .checkout, waitingWith: Pending())
        expect(messageBox, "The thread didn't open")
        openDetails()
        let merge = app.buttons["merge-231"].firstMatch
        expect(merge, "The pull request isn't in the details", within: 10)
        // On an iPad they may still be on their way in.
        merge.rest()
        merge.tap()
        let squash = app.buttons["Squash merge"].firstMatch
        expect(squash, "It doesn't ask", within: 5)
        XCTAssertFalse(try heard().contains("squash"), "It merged already")
        squash.tap()
        XCTAssertTrue(until { (try? heard().contains("squash")) == true }, "It doesn't merge")
        XCTAssertTrue(merge.goes(within: 10), "It can be merged again")
    }
}
