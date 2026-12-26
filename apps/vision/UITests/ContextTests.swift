import XCTest

/// What there is to know about a thread besides its messages.
extension SmokeTests {
    /// An iPad, which has room for them beside a thread only then.
    func layDown() {
        #if os(iOS)
            guard isPad else { return }
            XCUIDevice.shared.orientation = .landscapeLeft
            addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        #endif
    }

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private var hasColumn: Bool {
        #if os(visionOS)
            true
        #else
            isPad
        #endif
    }

    func testGoesToAThreadStartedFromThisOne() throws {
        layDown()
        try begin(in: .checkout, waitingWith: Pending(work: ["child"]))
        expect(messageBox, "The thread didn't open")
        openDetails()
        let child = details.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Speed up the search index'")
        ).firstMatch
        expect(child, "The thread it started isn't there", within: 5)
        let sum = details.buttons.matching(NSPredicate(format: "label MATCHES '1 (working )?thread'")).firstMatch
        expect(sum, "The line at the top doesn't count it", within: 5)
        let place = child.frame.minY
        sum.tap()
        if !hasColumn {
            XCTAssertTrue(until { child.frame.minY < place - 40 }, "The line doesn't lead to it")
            child.rest()
        }
        child.tap()
        expect(app.navigationBars["Speed up the search index"].firstMatch, "It didn't open")
        XCTAssertEqual(details.exists, hasColumn, "Only a column stays")
        app.navigationBars["Speed up the search index"].buttons.firstMatch.tap()
        expect(
            app.navigationBars["Fix the flaky checkout test"].firstMatch,
            "Back doesn't lead to the thread before", within: 5)
        XCTAssertTrue(
            until { messageBox.isHittable && messageBox.frame.maxY < app.frame.maxY },
            "Its message box is out of place: \(messageBox.frame)")
        startWriting()
        XCTAssertFalse(
            app.buttons["Go to the latest message"].firstMatch.comes(within: 1.5),
            "The messages don't go along with the box")
    }

    func testHasTheDetailsWhereThereIsRoom() throws {
        layDown()
        try begin(in: .checkout)
        expect(messageBox, "The thread didn't open")
        let button = app.buttons["details"].firstMatch
        guard hasColumn else {
            XCTAssertFalse(details.exists, "They lie over the thread before anyone asks")
            openDetails()
            app.buttons["Close"].firstMatch.tap()
            XCTAssertTrue(details.goes(), "They stay")
            return
        }
        expect(details, "They aren't beside the thread", within: 5)
        XCTAssertGreaterThan(details.frame.minX, messageBox.frame.maxX, "They're over the thread")
        let width = messageBox.frame.width
        button.tap()
        XCTAssertTrue(details.goes(), "They stay")
        #if os(visionOS)
            XCTAssertTrue(until { messageBox.frame.width >= width - 1 }, "The thread gets no room")
        #else
            XCTAssertEqual(messageBox.frame.width, width, "The thread gets wider")
        #endif
        choose(tab: "Search")
        choose(scope: "Open")
        listed(DemoThread.toggle.title).tap()
        expect(app.navigationBars[DemoThread.toggle.title].firstMatch, "It didn't open")
        XCTAssertFalse(details.comes(within: 1), "They come back by themselves")
        #if os(iOS)
            XCUIDevice.shared.orientation = .portrait
            openDetails()
            XCTAssertLessThan(details.frame.minX, messageBox.frame.maxX, "They aren't over the thread")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
            XCTAssertTrue(details.goes(), "They stay over the thread")
        #endif
    }
}
