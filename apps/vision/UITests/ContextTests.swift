import XCTest

/// What the page knows about a thread beside its messages.
extension SmokeTests {
    func testGoesToAThreadStartedFromThisOne() throws {
        #if os(iOS)
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom != .pad, "A phone's page doesn't have it")
            XCUIDevice.shared.orientation = .landscapeLeft
            addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        #endif
        try begin(in: .checkout)
        expect(messageBox, "The thread didn't open")
        #if os(iOS)
            // With both columns open the page has no room for its own.
            app.buttons["Hide Sidebar"].firstMatch.tap()
            openDetails()
            let button = app.buttons["Thread context"].firstMatch
            expect(button, "The details don't lead to it", within: 5)
            button.tap()
            let close = app.popovers.buttons["Close"].firstMatch
            expect(close, "The button doesn't show it", within: 5)
            XCTAssertEqual(
                close.frame.midX, button.frame.midX, accuracy: 400, "It isn't at its button")
            let started = app.popovers.buttons
        #else
            let started = app.scrollViews["Thread context"].firstMatch.buttons
        #endif
        let child = started.matching(
            NSPredicate(format: "label BEGINSWITH 'Speed up the search index'")
        ).firstMatch
        expect(child, "The thread it started isn't there", within: 5)
        child.tap()
        expect(app.navigationBars["Speed up the search index"].firstMatch, "It didn't open")
    }
}
