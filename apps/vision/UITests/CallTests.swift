import XCTest

/// Calls that show what they did instead of what they printed.
extension SmokeTests {
    private var calls: XCUIElementQuery { conversation.buttons.matching(identifier: "call") }

    private func call(_ title: String, _ value: String = "") -> XCUIElement {
        // Nothing contains an empty text, for a predicate.
        let format = "identifier == 'call' AND label BEGINSWITH %@" + (value.isEmpty ? "" : " AND value CONTAINS %@")
        return conversation.buttons.matching(NSPredicate(format: format, argumentArray: [title, value])).firstMatch
    }

    private func value(_ element: XCUIElement) -> String { (try? element.snapshot())?.value as? String ?? "" }

    /// Brings a card of the last strip into view. Which way to go, one that isn't made yet
    /// can't tell.
    private func bring(_ card: XCUIElement, back isBack: Bool = false) {
        let runs = conversation.descendants(matching: .any).matching(identifier: "run")
        let run = runs.element(boundBy: max(runs.count - 1, 0))
        for _ in 0..<8 where !(card.exists && card.frame.minX >= app.frame.minX - 1 && card.frame.maxX <= app.frame.maxX + 1) {
            let isAhead = card.exists ? card.frame.minX < app.frame.minX : isBack
            let (from, to) = isAhead ? (0.2, 0.8) : (0.8, 0.2)
            // By its titles, as a terminal below them scrolls by itself. At the end of a thread,
            // they may be under the bar.
            let (place, bar) = (run.frame, app.navigationBars.firstMatch)
            let top = max(place.minY + place.height * 0.1, bar.exists ? bar.frame.maxY + 12 : 0)
            let y = (top - place.minY) / max(place.height, 1)
            run.coordinate(withNormalizedOffset: CGVector(dx: from, dy: y)).press(
                forDuration: 0.05, thenDragTo: run.coordinate(withNormalizedOffset: CGVector(dx: to, dy: y)),
                withVelocity: .slow, thenHoldForDuration: 0.1)
            run.rest()
        }
        card.rest()
    }

    private func assertOneHeight() {
        let heights = calls.allElementsBoundByIndex.map(\.frame.height)
        XCTAssertLessThan((heights.max() ?? 0) - (heights.min() ?? 0), 1, "Some are higher than others: \(heights)")
    }

    func testShowsTheThreadsOfACall() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["looks-threads", "news", "looks-mentions"]))
        let started = call("Started a thread")
        expect(started, "The thread that was started isn't there")
        XCTAssertTrue(
            until { value(started).contains("Fix the flaky checkout test") && value(started).contains("Find out why") },
            value(started))
        // The list leaves out one that was archived, so it's read by itself.
        let archived = call("Settled 4 threads")
        bring(archived)
        XCTAssertTrue(
            until { value(archived).contains("Measure the contrast of all pages, Settled") }, value(archived))
        let failed = call("bb thread tell", "Failed, Exit 1")
        bring(failed)
        XCTAssertTrue(failed.exists, "What failed doesn't look like it")
        assertOneHeight()
        bring(started)
        started.tap()
        let message = "The checkout test fails about one run in five. Find out why."
        expect(conversation.staticTexts[message].firstMatch, "It doesn't lead to the thread")
    }

    func testNamesTheThreadsOfAnAnswer() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["looks-mentions"]))
        let mention = conversation.descendants(matching: .any).matching(identifier: "mention")
        reach(mention.firstMatch, in: conversation)
        XCTAssertTrue(until { mention.count == 3 }, "\(mention.count) threads are mentioned")
        let named = conversation.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH 'The test is with Fix the flaky checkout test now'"))
        XCTAssertTrue(until { named.count == 1 }, "The answer has ids for names")
    }

    func testOpensAThreadThePersonMentioned() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["looks-asked"]))
        let asked = conversation.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH 'Ask Fix the flaky checkout test about theme.ts'")
        ).firstMatch
        expect(asked, "The message has no names")
        asked.rest()
        // In the middle of the thread's name, which comes after the first word.
        place(140, 11, in: asked).tap()
        let message = "The checkout test fails about one run in five. Find out why."
        expect(conversation.staticTexts[message].firstMatch, "It doesn't lead to the thread")
    }

    func testBeginsWithWhatATurnCameTo() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["looks-ended"]))
        let decision = call("1 question", "Should the theme go out today?")
        expect(decision, "What it came to isn't there")
        decision.rest()
        XCTAssertGreaterThanOrEqual(decision.frame.minX, app.frame.minX, "It's only partly in view")
        XCTAssertLessThanOrEqual(decision.frame.maxX, app.frame.maxX + 1, "It isn't in view")
        let first = call("make format")
        bring(first, back: true)
        XCTAssertTrue(first.isHittable, "The strip doesn't go back to its first call")
    }

    func testShowsDecisionsInSmall() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["looks-steps", "looks-decisions"]))
        let current = call("2 questions, 1 next step", "Open")
        expect(current, "The card that's up isn't there")
        XCTAssertTrue(call("1 question", "Dark, Answered").exists, "It doesn't say what the answer was")
        XCTAssertTrue(call("1 question", "Replaced").exists, "It doesn't say what became of the one before")
        current.rest()
        current.press(forDuration: 1.2)
        let whole = app.buttons["Show the call"].firstMatch
        expect(whole, "There's no way to all of it", within: 5)
        whole.tap()
        let large = app.textViews["large-call"].firstMatch
        XCTAssertTrue(until { (large.value as? String ?? "").contains("Posted.") }, "The whole call doesn't open")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(large.goes(), "It doesn't close")
        current.tap()
        expect(app.descendants(matching: .any)["decision-card"].firstMatch, "The card doesn't open", within: 10)
    }

    func testShowsWhatOtherCallsDid() throws {
        try begin(in: .toggle, waitingWith: Pending(
            rows: ["looks-pull", "news", "looks-github", "news", "looks-work", "news", "looks-waiting"]))
        let snoozed = call("Snoozed", "or when demo#211 changes")
        // Where there's little room, it opens at the first of what's new.
        reach(snoozed, in: conversation)
        expect(snoozed, "Nothing says until when it sleeps")
        XCTAssertTrue(call("Status", "The dark theme waits").exists, "The status isn't there")
        XCTAssertTrue(call("contrast of chart labels", "A palette of twelve").exists, "What was found isn't there")
        XCTAssertTrue(call("New automation", "Weekdays, 8:30").exists, "The automation isn't there")
        // Each of these ends with one of them, so that's where its strip begins.
        reach(call("Committed and pushed"), in: conversation, down: false)
        let tests = call("Tests", "2 failed, 71 passed, 3 skipped")
        XCTAssertTrue(value(tests).contains("keeps the icon's contrast"), value(tests))
        XCTAssertTrue(call("Tests", "128 passed").exists, "Other tests aren't there")
        XCTAssertTrue(call("Committed and pushed", "6 files, 142 lines added").exists, "The commit isn't there")
        reach(call("Checks"), in: conversation, down: false)
        XCTAssertTrue(
            call("Opened a pull request", "Add a dark theme to the settings").exists, "What was opened isn't there")
        let merged = call("Merged a pull request", "Onboarding in three steps, demo#211")
        XCTAssertTrue(until { merged.exists }, "It doesn't know the pull request by its number")
        XCTAssertTrue(call("Closed 3").exists, "Several aren't there")
        XCTAssertTrue(call("Checks", "1 failed, 1 running, 3 passed, e2e").exists, "The checks aren't there")
        assertOneHeight()
        let written = call("Wrote on a pull request", "Keep coupons when a guest signs in, draft, checks running")
        reach(written, in: conversation, down: false)
        XCTAssertTrue(written.exists, "It doesn't know what a link's card knows")
    }
}
