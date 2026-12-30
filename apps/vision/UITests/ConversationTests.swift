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

    private func large(_ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'large-picture' AND label == %@", title)
        ).firstMatch
    }

    /// What's on the clipboard can't be read without the system asking, but whether it's new can.
    func testCopiesCode() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["code"]))
        let words = conversation.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH 'FF04-3EF3 is the code'")
        ).firstMatch
        expect(words, "The answer is missing")
        reveal(words)
        /// In the first of its two lines, or in the middle of one that has one.
        func spot(_ element: XCUIElement, _ x: Double, up: Double = 11) -> XCUICoordinate {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: x, dy: -up))
        }
        var last = UIPasteboard.general.changeCount
        func copies() -> Bool {
            let isNew = until(within: 3) { UIPasteboard.general.changeCount != last }
            last = UIPasteboard.general.changeCount
            return isNew
        }
        spot(words, 45).tap()
        XCTAssertTrue(copies(), "A tap on code doesn't copy it")
        // What's written after it.
        spot(words, 150).tap()
        let block = conversation.scrollViews.containing(
            NSPredicate(format: "label BEGINSWITH 'gh workflow'")
        ).firstMatch
        spot(block, 200, up: 0).press(forDuration: 0.05, thenDragTo: spot(block, 60, up: 0))
        XCTAssertFalse(copies(), "It copied without being asked to")
        spot(words, 45).press(forDuration: 0.8)
        expect(menuItem("Message"), "It hides what can be done with the message", within: 5)
        chooseMenuItem("Copy")
        XCTAssertTrue(copies(), "Its menu doesn't copy it")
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
}
