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
        /// The tab built first once stood lower than the others.
        func testHasItsButtonsAtOneHeightInEveryTab() throws {
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom != .pad, "A phone's tabs are at the bottom")
            XCUIDevice.shared.orientation = .landscapeLeft
            defer { XCUIDevice.shared.orientation = .portrait }
            try begin(at: "Inbox", having: .queue)
            expect(app.descendants(matching: .any)["panel"].firstMatch, "Nothing waits")
            let height = app.buttons["person"].firstMatch.frame.minY
            for tab in ["Active", "Coordinators", "Search"] {
                choose(tab: tab)
                XCTAssertTrue(until { tabButton(tab).isSelected }, "“\(tab)” doesn't open")
                XCTAssertTrue(
                    until {
                        let button = app.buttons.matching(identifier: "person")
                            .allElementsBoundByIndex.first(where: \.isHittable)
                        return button.map { abs($0.frame.minY - height) < 1 } ?? false
                    }, "The buttons of “\(tab)” aren't where the Inbox has them")
            }
        }

        /// They're over the list, so they go and come with it.
        func testHasTheTabsOverTheList() throws {
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom != .pad, "A phone's tabs are at the bottom")
            XCUIDevice.shared.orientation = .landscapeLeft
            defer { XCUIDevice.shared.orientation = .portrait }
            try begin(in: .toggle)
            expect(threadActions, "The thread didn't open")
            for tab in ["Inbox", "Active", "Coordinators", "Search"] {
                XCTAssertLessThan(
                    tabButton(tab).frame.maxX, threadActions.frame.minX, "“\(tab)” isn't over the list")
            }
            app.buttons["Hide Sidebar"].firstMatch.tap()
            XCTAssertTrue(
                until { !tabButton("Active").exists || !tabButton("Active").isHittable },
                "The tabs stay without their list")
            app.buttons["Show Sidebar"].firstMatch.tap()
            // Every tab has columns of its own, which forgot about the list.
            for tab in ["Inbox", "Active", "Coordinators", "Search"] {
                XCTAssertTrue(until { tabButton(tab).isHittable }, "“\(tab)” didn't come back")
                choose(tab: tab)
                XCTAssertTrue(
                    until { tabButton(tab).isSelected && tabButton(tab).isHittable },
                    "“\(tab)” comes without its list")
            }
        }
    #endif
}
