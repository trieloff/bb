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
            XCTAssertTrue(until { messageBox.frame.width >= width }, "The thread gets no room")
        #else
            XCTAssertEqual(messageBox.frame.width, width, "The thread gets wider")
        #endif
        listed("Write onboarding docs").tap()
        expect(app.navigationBars["Write onboarding docs"].firstMatch, "It didn't open")
        XCTAssertFalse(details.comes(within: 1), "They come back by themselves")
        #if os(iOS)
            XCUIDevice.shared.orientation = .portrait
            openDetails()
            XCTAssertLessThan(details.frame.minX, messageBox.frame.maxX, "They aren't over the thread")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
            XCTAssertTrue(details.goes(), "They stay over the thread")
        #endif
    }

    /// Changes are found the same way, but the demo has no Git plugin.
    func testOpensThePagesInfo() throws {
        layDown()
        try begin(in: .checkout)
        expect(messageBox, "The thread didn't open")
        openDetails()
        let info = details.buttons["open-info"].firstMatch
        reach(info, in: details)
        info.tap()
        expect(inPage("Show thread info panel"), "The page's panel didn't open")
        let refusal = conversation.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'offered here'")
        ).firstMatch
        XCTAssertFalse(refusal.comes(within: 5), "It says there's no such thing")
        guard hasColumn else { return }
        // The panel has the details' column, and the messages stay beside it.
        XCTAssertTrue(details.goes(), "The details leave it no room")
        let panel = inPage("Show thread info panel")
        XCTAssertGreaterThan(panel.frame.minX, messageBox.frame.maxX, "It's over the thread")
        let button = app.buttons["details"].firstMatch
        XCTAssertEqual(button.label, "Hide right panel")
        button.tap()
        expect(details, "The details don't come back", within: 5)
        #if os(iOS)
            // Where it's over the thread, the same button closes it.
            XCUIDevice.shared.orientation = .portrait
            XCTAssertTrue(details.goes(), "They stay beside the thread")
            openDetails()
            reach(info, in: details)
            info.tap()
            XCTAssertTrue(until { button.label == "Hide right panel" }, "It can't be closed")
            button.tap()
            XCTAssertTrue(until { button.label == "Details" }, "It stays")
            XCTAssertFalse(details.comes(within: 1), "The details come in its place")
            startWriting()
            XCTAssertFalse(details.comes(within: 1.5), "They're beside the thread as one writes")
        #endif
    }
}
