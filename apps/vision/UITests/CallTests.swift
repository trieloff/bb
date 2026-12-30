import XCTest

/// Calls that show what they did instead of what they printed.
extension SmokeTests {
    private var calls: XCUIElementQuery { conversation.buttons.matching(identifier: "call") }

    private func call(_ title: String, _ value: String = "") -> XCUIElement {
        // Nothing contains an empty text, for a predicate.
        let format = "identifier == 'call' AND label BEGINSWITH %@" + (value.isEmpty ? "" : " AND value CONTAINS %@")
        return conversation.buttons.matching(NSPredicate(format: format, argumentArray: [title, value])).firstMatch
    }

    private func value(_ element: XCUIElement) -> String { element.seen?.value as? String ?? "" }

    /// Brings a card of the last strip into view. Which way to go, one that isn't made yet
    /// can't tell.
    private func bring(_ card: XCUIElement, back isBack: Bool = false) {
        let runs = conversation.descendants(matching: .any).matching(identifier: "run")
        let run = runs.element(boundBy: max(runs.count - 1, 0))
        let window = app.frame
        for _ in 0..<8 {
            let now = card.place
            if let now, now.minX >= window.minX - 1, now.maxX <= window.maxX + 1 { break }
            let isAhead = now.map { $0.minX < window.minX } ?? isBack
            let (from, to) = isAhead ? (0.2, 0.8) : (0.8, 0.2)
            // By its titles, as a terminal below them scrolls by itself. At the end of a thread,
            // they may be under the bar.
            let (place, bar) = (run.frame, app.navigationBars.firstMatch)
            let top = max(place.minY + place.height * 0.1, bar.exists ? bar.frame.maxY + 12 : 0)
            let y = (top - place.minY) / max(place.height, 1)
            run.coordinate(withNormalizedOffset: CGVector(dx: from, dy: y)).press(
                forDuration: 0.05, thenDragTo: run.coordinate(withNormalizedOffset: CGVector(dx: to, dy: y)),
                withVelocity: .default, thenHoldForDuration: 0.1)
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
        assertOneHeight()
        bring(started)
        started.tap()
        let message = "The checkout test fails about one run in five. Find out why."
        expect(conversation.staticTexts[message].firstMatch, "It doesn't lead to the thread")
    }
}
