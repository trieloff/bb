import XCTest

/// The latest screenshots behind the plus button. The stand-in server puts pictures of its
/// own into the simulator's photos.
extension SmokeTests {
    private var add: XCUIElement { app.buttons["composer-add"].firstMatch }
    private var tray: XCUIElement { app.otherElements["shots"].firstMatch }
    private var shots: XCUIElementQuery { tray.images.matching(identifier: "PXGGridLayout-Info") }

    private struct Shots: Encodable { let device: String; let names: [String] }

    private func take(_ names: String...) throws {
        let device = try XCTUnwrap(ProcessInfo.processInfo.environment["SIMULATOR_UDID"])
        try ask("shots", JSONEncoder().encode(Shots(device: device, names: names)))
    }

    private func switchThemOn() {
        expect(add, "The message box has no plus")
        add.tap()
        expect(menuItem("Screenshots"), "The menu has no screenshots", within: 5)
        chooseMenuItem("Screenshots")
        expect(tray, "The tray doesn't open")
        closeNotice()
        expect(shots.firstMatch, "There are no screenshots")
        shots.firstMatch.rest()
    }

    /// Until one is chosen, the system says each time what the app gets to see.
    private func closeNotice() {
        let ok = tray.buttons["OK"].firstMatch
        guard ok.comes(within: 3) else { return }
        let isGone = until(within: 10) {
            if ok.exists { ok.tap() }
            return ok.goes(within: 2)
        }
        XCTAssertTrue(isGone, "The system's notice can't be closed: the tray gets no touches")
    }

    /// Asked of one that isn't there, `isSelected` would fail the test.
    private func isMarked(_ index: Int) -> Bool {
        (try? shots.element(boundBy: index).snapshot())?.isSelected ?? false
    }

    /// In a simulator that has just started, the notice may come late and take the tap.
    private func choose(_ index: Int) {
        let isChosen = until(within: 20) {
            shots.element(boundBy: index).tap()
            if until(within: 3, { isMarked(index) }) { return true }
            closeNotice()
            return isMarked(index)
        }
        XCTAssertTrue(isChosen, "It isn't marked")
    }

    private func attached(_ count: Int) -> Bool {
        let remove = NSPredicate(format: "label BEGINSWITH 'Remove '")
        return until { app.buttons.matching(remove).count == count }
    }

    func testAttachesTheLatestScreenshots() throws {
        try take("home-light", "phone-light")
        try begin(in: .checkout)
        startWriting()
        let place = messageBox.frame
        switchThemOn()
        XCTAssertEqual(messageBox.frame, place, "The tray moves the box")
        XCTAssertLessThanOrEqual(tray.frame.maxY, place.minY, "The tray covers the box")
        XCTAssertEqual(add.label, "More")

        choose(0)
        choose(1)
        XCTAssertEqual(messageBox.frame, place, "What's attached moves the tray")
        shots.element(boundBy: 0).tap()
        XCTAssertTrue(until { !isMarked(0) }, "It can't be taken back")

        // The system's picker may take half a minute to show it, longer while it stays in front.
        #if os(iOS)
            try beAway { try take("phone-dark") }
        #else
            try take("phone-dark")
        #endif
        XCTAssertTrue(until(within: 40) { isMarked(2) }, "A new one doesn't turn up first")

        tapBox()
        app.typeText("Look")
        XCTAssertTrue(tray.goes(), "The tray stays while one writes")
        XCTAssertEqual(message, "Look")
        XCTAssertTrue(attached(1), "Not just the other one is attached")
    }

    func testAttachesARecordingOfTheScreen() throws {
        try take("home-light")
        try take("recording")
        try begin(in: .checkout)
        switchThemOn()
        choose(0)
        tapBox()
        app.typeText("Look")
        XCTAssertTrue(tray.goes(), "The tray stays while one writes")
        let remove = NSPredicate(format: "label BEGINSWITH 'Remove ' AND label ENDSWITH[c] '.mov'")
        XCTAssertTrue(until { app.buttons.matching(remove).count == 1 }, "The newest isn't the recording")
        XCTAssertEqual(message, "Look")
    }

    func testHasTheMenuBehindTheTray() throws {
        try take("home-light")
        try begin()
        app.buttons["New thread"].firstMatch.tap()
        expect(app.buttons["project"].firstMatch, "It isn't a new thread")
        switchThemOn()
        choose(0)
        add.tap()
        expect(menuItem("Photos"), "A second tap doesn't open the menu", within: 5)
        XCTAssertFalse(tray.exists, "The tray is under the menu")
        chooseMenuItem("Screenshots")
        add.rest()
        add.tap()
        expect(menuItem("Photos"), "Without the tray, a tap doesn't open the menu", within: 5)
        XCTAssertFalse(tray.exists, "It can't be switched off")
    }

    /// The page for a new thread has them among the project's issues.
    func testBeginsWithAnIssueAndAScreenshot() throws {
        #if os(iOS)
            try take("home-light")
        #endif
        try begin()
        app.buttons["New thread"].firstMatch.tap()
        let shop = app.buttons.matching(identifier: "project")["storefront"].firstMatch
        expect(shop, "It isn't a new thread")
        shop.tap()
        let issue = app.buttons["wall-issue"].firstMatch
        expect(issue, "The project's issues don't show up")
        XCTAssertTrue(issue.label.hasPrefix("Issue 97, Logo is hard to see"), issue.label)
        issue.rest()
        issue.tap()
        XCTAssertTrue(until { issue.isSelected }, "It isn't marked")
        XCTAssertEqual(message.trimmingCharacters(in: .whitespaces), "#97")
        issue.tap()
        XCTAssertTrue(until { !issue.isSelected }, "It can't be taken back")

        let ask = app.buttons["ask-for-shots"].firstMatch
        expect(ask, "The screenshots aren't offered")
        #if os(iOS)
            ask.tap()
            // Photos may have been allowed in an earlier run.
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard")
                .buttons["Allow Full Access"].firstMatch
            if allow.comes(within: 5) {
                allow.rest()
                // A tap while the question still opens is lost.
                let isAnswered = until(within: 10) {
                    if allow.exists { allow.tap() }
                    return allow.goes(within: 2)
                }
                XCTAssertTrue(isAnswered, "The system's question stays")
            }
            let shot = app.buttons["wall-shot"].firstMatch
            expect(shot, "The screenshots don't show up")
            shot.rest()
            shot.tap()
            XCTAssertTrue(until { shot.isSelected }, "It isn't marked")
            XCTAssertTrue(attached(1), "It isn't attached")
        #endif
        // On Apple Vision Pro nothing can answer the system's question, which would then stay
        // over the app for the tests that follow.
    }

    private func tapBox() { messageBox.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
}
