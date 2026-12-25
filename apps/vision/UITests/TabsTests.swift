import XCTest

/// Going about between the four tabs.
extension SmokeTests {
    func testFindsAThreadByItsName() throws {
        try begin()
        expect(threads.cells.firstMatch, "The native list didn't load")
        search(for: "flaky")
        XCTAssertTrue(
            thread("Add a dark mode toggle").goes(), "It lists what doesn't have the name")
        let row = finding("Fix the flaky checkout test")
        expect(row, "It isn't found", within: 10)
        row.tap()
        expectThread("Fix the flaky checkout test", "It doesn't open")
    }

    /// The tabs choose what's in the list, not what's beside it.
    func testKeepsTheThreadFromTabToTab() throws {
        #if os(iOS)
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom != .pad, "A phone's thread covers the tabs")
            XCUIDevice.shared.orientation = .landscapeLeft
            defer { XCUIDevice.shared.orientation = .portrait }
        #endif
        try begin()
        listed("Fix the flaky checkout test").tap()
        expectThread("Fix the flaky checkout test", "It doesn't open")
        expect(messageBox, "It has no message box")
        for tab in ["Coordinators", "Active", "Search"] {
            choose(tab: tab)
            expectThread("Fix the flaky checkout test", "“\(tab)” puts it away")
            expect(conversation, "“\(tab)” shows it without its messages")
            XCTAssertTrue(until { messageBox.isHittable }, "“\(tab)” shows it without its box")
        }
    }

    #if os(iOS)
        /// The sidebars float over the window: whether they're there or not, the thread
        /// stays where it is.
        func testKeepsTheThreadInItsPlaceBesideTheSidebars() throws {
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom != .pad, "A phone's list is before the thread")
            XCUIDevice.shared.orientation = .landscapeLeft
            defer { XCUIDevice.shared.orientation = .portrait }
            try begin(in: .toggle)
            expect(messageBox, "The thread didn't open")
            expect(details, "The details aren't beside it")
            for tab in ["Inbox", "Active", "Coordinators", "Search"] {
                XCTAssertLessThan(
                    tabButton(tab).frame.maxX, threadActions.frame.minX, "“\(tab)” isn't over the list")
            }
            let place = messageBox.frame
            app.buttons["details"].firstMatch.tap()
            XCTAssertTrue(details.goes(), "The details stay")
            XCTAssertEqual(messageBox.frame, place, "The thread moves as the details go")
            app.buttons["Hide Sidebar"].firstMatch.tap()
            XCTAssertTrue(until { !isInSight(tabButton("Active")) }, "The list stays")
            XCTAssertEqual(messageBox.frame, place, "The thread moves as the list goes")
            app.buttons["Show Sidebar"].firstMatch.tap()
            for tab in ["Inbox", "Active", "Coordinators", "Search"] {
                XCTAssertTrue(until { isInSight(tabButton(tab)) }, "“\(tab)” didn't come back")
            }
        }

        /// Upright there's room for one thing, so the list lies over it until something
        /// was chosen.
        func testLaysTheListOverAnUprightThread() throws {
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom != .pad, "A phone's list is before the thread")
            try begin()
            listed("Fix the flaky checkout test").tap()
            expectThread("Fix the flaky checkout test", "It doesn't open")
            XCTAssertTrue(until { !isInSight(tabButton("Active")) }, "The list stays over the thread")
            expect(messageBox, "It has no message box")
            let place = messageBox.frame

            app.buttons["Show Sidebar"].firstMatch.tap()
            XCTAssertTrue(until { isInSight(tabButton("Active")) }, "The list doesn't come")
            XCTAssertEqual(messageBox.frame, place, "The thread moves for the list")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
            XCTAssertTrue(until { !isInSight(tabButton("Active")) }, "A tap beside it doesn't close it")

            app.buttons["details"].firstMatch.tap()
            expect(details, "The details don't open", within: 5)
            XCTAssertEqual(messageBox.frame, place, "The thread moves for the details")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
            XCTAssertTrue(details.goes(), "A tap beside them doesn't close them")
        }

        private func isInSight(_ element: XCUIElement) -> Bool {
            element.exists && element.isHittable
        }
    #endif
}
