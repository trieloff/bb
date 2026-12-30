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

    /// Brings something further down out from under the message box, and no further.
    private func raise(_ element: XCUIElement) {
        element.rest()
        let frame = conversation.frame
        // A Vision Pro takes no drag that's told from the window's corner.
        let start = conversation.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        var last = Double.infinity
        for _ in 0..<5 {
            let rest = element.frame.maxY - (frame.minY + frame.height * 0.7)
            // Or it's at the end.
            guard rest > 0, rest < last - 1 else { return }
            last = rest
            let way = min(rest + 20, frame.height * 0.45)
            start.press(
                forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -way)),
                withVelocity: .slow, thenHoldForDuration: 0.1)
            element.rest()
        }
    }

    private func call(_ title: String) -> XCUIElement {
        conversation.buttons.matching(
            NSPredicate(format: "identifier == 'call' AND label CONTAINS %@", title)
        ).firstMatch
    }

    /// The text of the call that's open large.
    private var output: String {
        app.textViews["large-call"].firstMatch.value as? String ?? ""
    }

    /// What's large grew out of its card, which may be elsewhere by the time it closes.
    func testClosesWhatIsLargeOnceItsCardIsOutOfSight() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["looks-steps"]))
        let first = conversation.buttons.matching(identifier: "call").firstMatch
        expect(first, "What the agent did isn't there")
        reveal(first)
        first.rest()
        let large = app.textViews["large-call"].firstMatch
        let close = app.buttons["Close"].firstMatch
        first.tap()
        expect(large, "It doesn't open")
        // The thread goes on behind it.
        try change(.toggle, to: Pending(rows: ["looks-steps", "news", "links", "report"]))
        _ = until(within: 3) { !first.exists }
        close.tap()
        XCTAssertTrue(large.goes(), "It doesn't close")
        // Nothing invisible stays over the thread.
        XCTAssertTrue(until { messageBox.isHittable }, "The thread gets no touches")
        startWriting()

        // Closed before it has finished opening.
        reveal(first)
        first.rest()
        first.tap()
        expect(close, "It doesn't open again")
        close.tap()
        XCTAssertTrue(large.goes(), "It opens after all")
        XCTAssertTrue(first.isHittable, "The card is gone")
    }

    func testOpensWhatTheAgentDid() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["steps", "news"]))
        let failed = call("Tests")
        expect(failed, "What the agent did isn't there")
        reveal(failed)
        let run = conversation.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'run' AND label == '6 steps'")
        ).firstMatch
        XCTAssertTrue(run.exists, "They aren't in one strip")

        // It begins with what it came to, and the ones before are beside that.
        for _ in 0..<4 where failed.frame.minX < app.frame.minX {
            // Its lower half may be under what waits in the thread.
            run.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.1)).press(
                forDuration: 0.05,
                thenDragTo: run.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.1)),
                withVelocity: .slow, thenHoldForDuration: 0.1)
            run.rest()
        }
        XCTAssertGreaterThanOrEqual(failed.frame.minX, app.frame.minX, "They don't scroll")
        failed.rest()
        XCTAssertEqual(
            failed.value as? String, "1 failed, 71 passed, src/header.test.ts > keeps the icon's contrast")
        failed.tap()
        XCTAssertTrue(until { output.contains("71 passed") }, "It doesn't open: \(output)")
        XCTAssertTrue(output.contains("$ cd /demo && pnpm test"), output)
        XCTAssertFalse(output.contains("\u{1B}"), "It has the codes for the colours")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.textViews["large-call"].goes(), "It doesn't close")
        XCTAssertTrue(failed.isHittable, "The strip went elsewhere")
    }

    func testShowsHowACommandGoes() throws {
        try begin(
            in: .toggle, waitingWith: Pending(work: ["running"], rows: ["running"], isBusy: true))
        let build = call("pnpm build")
        expect(build, "The command isn't there")
        XCTAssertEqual(build.value as? String, "Running")
        let step = app.descendants(matching: .any)["working"].firstMatch
        XCTAssertFalse(step.comes(within: 2), "What runs is said twice")
        try change(.toggle, to: Pending(work: ["running"], rows: ["broken"], isBusy: true))
        expect(step, "Nothing says what the agent is at", within: 10)
        XCTAssertTrue(
            until(within: 10) { build.value as? String == "Failed, Exit 2" }, "Nothing says that it failed")
    }

    func testShowsPicturesSideBySide() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["pictures", "compared", "gone"]))
        let strips = conversation.descendants(matching: .any).matching(identifier: "pictures")
        // One of the five is gone, and so is the only one of the last strip.
        let labels = { ["4 pictures", "2 pictures"].map { strips[$0].exists } }
        XCTAssertTrue(
            until(within: 20) { labels() == [true, true] && strips.count == 2 }, "\(labels()) of \(strips.count)")
        let light = conversation.buttons.matching(
            NSPredicate(format: "identifier == 'picture' AND label == 'Light'")
        ).firstMatch
        reach(light, in: conversation, down: false)
        XCTAssertTrue(until { light.isEnabled }, "It doesn't load")
        light.rest()
        light.tap()
        let large = large("Light")
        expect(large, "It doesn't open large", within: 10)
        large.rest()
        large.swipeLeft()
        XCTAssertTrue(until { self.large("Dark").isHittable }, "A swipe doesn't go to the next")
        // Two taps go closer, where a move only looks around, and two more go back.
        let dark = self.large("Dark")
        dark.rest()
        dark.doubleTap()
        dark.rest()
        dark.swipeRight(velocity: .slow)
        XCTAssertTrue(dark.exists && dark.isHittable, "It went on while it was close")
        dark.doubleTap()
        dark.rest()
        #if os(visionOS)
            app.buttons["close-picture"].firstMatch.tap()
        #else
            dark.swipeDown(velocity: .fast)
        #endif
        XCTAssertTrue(app.buttons["close-picture"].firstMatch.goes(), "It stays large")
        XCTAssertTrue(until { light.isHittable }, "The thread isn't back")
    }

    /// One that's only linked to opens the same way, not beside the thread.
    func testOpensALinkedPictureLarge() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["compared", "linked"]))
        let link = conversation.descendants(matching: .any).matching(
            NSPredicate(format: "label == 'The cart in the light'")
        ).firstMatch
        expect(link, "The link isn't there")
        reach(link, in: conversation)
        place(30, 10, in: link).tap()
        let cart = large("The cart in the light")
        expect(cart, "It doesn't open large", within: 10)
        cart.rest()
        cart.swipeRight()
        XCTAssertTrue(until { self.large("Dark").isHittable }, "The thread's others aren't with it")
        app.buttons["close-picture"].firstMatch.tap()
        XCTAssertTrue(app.buttons["close-picture"].firstMatch.goes(), "It stays large")
    }

    private func large(_ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'large-picture' AND label == %@", title)
        ).firstMatch
    }

    /// The numbers stand in the margin, and are still said with their words.
    func testReadsTheListsOfAReport() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["report"]))
        let items = ["1.": "Try it on a phone", "2.": "Tell support"].map { mark, words in
            conversation.descendants(matching: .any).matching(
                NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", mark, words)
            ).firstMatch
        }
        for item in items { expect(item, "It isn't read as one", within: 20) }
        let heading = conversation.staticTexts["Before you release"].firstMatch
        XCTAssertTrue(items.allSatisfy { $0.frame.minX < heading.frame.minX }, "They don't hang")
    }

    func testShowsWhatLinksLeadTo() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["links"]))
        let strip = conversation.descendants(matching: .any).matching(identifier: "links").firstMatch
        // One of the five can't be read, and one only by opening it.
        XCTAssertTrue(until(within: 20) { strip.exists && strip.label == "4 links" }, strip.exists ? strip.label : "")
        let merge = strip.buttons["merge-link"].firstMatch
        reach(merge, in: conversation, down: false)
        XCTAssertTrue(strip.staticTexts["Open"].firstMatch.exists, "It doesn't say how the pull request stands")
        merge.rest()
        merge.tap()
        let sure = app.buttons.matching(NSPredicate(format: "label == 'Merge'")).firstMatch
        expect(sure, "It doesn't ask first", within: 5)
        XCTAssertFalse(try heard().contains(#""action":"merge""#), "It did it unasked")
        sure.rest()
        sure.tap()
        XCTAssertTrue(try until { try heard().contains(#""action":"merge""#) }, (try? heard()) ?? "")
        expect(strip.staticTexts["Asked to merge"].firstMatch, "It doesn't say it was asked", within: 5)
    }

    func testShowsWhatEachLinkIs() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["kinds"]))
        let strip = conversation.descendants(matching: .any).matching(identifier: "links").firstMatch
        XCTAssertTrue(until(within: 20) { strip.exists && strip.label == "13 links" }, strip.exists ? strip.label : "")
        reach(strip, in: conversation)
        let height = strip.frame.height
        for start in [
            "Mira Example on X: Dark mode is done.", "Jon Sample on X: The new settings, side by side., with a photo",
            "Pull request 215 in shop: Keep coupons when a guest signs in, draft, checks running",
            "Issue 198 in shop: Coupon is gone after signing in, open", "Comment on 198 in shop",
            "Run in shop: Keep coupons when a guest signs in, failed", "File in shop: src/basket.ts",
        ] {
            let card = strip.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == 'link-card' AND label BEGINSWITH %@", start)).firstMatch
            func isInView() -> Bool {
                card.exists && app.frame.contains(CGPoint(x: card.frame.midX, y: card.frame.midY))
            }
            for _ in 0..<8 where !isInView() { strip.swipeLeft(velocity: .slow) }
            XCTAssertTrue(isInView(), "There's no card that says “\(start)”")
        }
        XCTAssertEqual(strip.frame.height, height, accuracy: 1, "What came changed the size of the cards")
    }

    private func cell(_ words: String, in place: XCUIElement? = nil) -> XCUIElement {
        (place ?? conversation).staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch
    }

    func testReadsATable() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["table-load", "table-six"]))
        let six = conversation.descendants(matching: .any)["open-large-table"].firstMatch
        let courier = cell("Way, Courier")
        expect(courier, "A cell isn't read with the name of its column", within: 20)

        // One with a thread among its words is as high as that takes.
        let hose = cell("What (30-minute average), A hose named")
        reveal(hose)
        XCTAssertTrue(hose.label.contains("Fix the flaky checkout test"), hose.label)
        XCTAssertLessThanOrEqual(
            hose.frame.maxY, cell("What (30-minute average), Greenhouse").frame.minY, "The rows overlap")

        // Pushed aside, what a row is about stays.
        raise(courier)
        if six.exists {
            let place = courier.frame.minX
            let tracking = cell("Tracking, yes, live")
            let before = tracking.frame.minX
            let row = courier.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            row.withOffset(CGVector(dx: 260, dy: 0)).press(
                forDuration: 0.05, thenDragTo: row.withOffset(CGVector(dx: 120, dy: 0)),
                withVelocity: .slow, thenHoldForDuration: 0.1)
            XCTAssertTrue(until { tracking.frame.minX < before - 60 }, "It isn't pushed aside")
            XCTAssertEqual(courier.frame.minX, place, accuracy: 1.5, "What the row is about goes, too")

            raise(six)
            six.tap()
            let large = app.descendants(matching: .any)["large-table"].firstMatch
            expect(large, "It doesn't open large", within: 5)
            expect(cell("Best for, People around", in: large), "Not all of it is there")
            app.buttons["Close"].firstMatch.tap()
            XCTAssertTrue(large.goes(), "It doesn't close")
            reveal(courier)
        }
        courier.press(forDuration: 0.8)
        expect(menuItem("Copy table"), "The table has no menu", within: 5)
        expect(menuItem("Select text…"), "It hides what can be done with the message", within: 5)
        chooseMenuItem("Copy table")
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
