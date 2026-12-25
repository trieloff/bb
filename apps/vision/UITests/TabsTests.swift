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

    func testEachTabKeepsItsThread() throws {
        #if os(iOS)
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom != .pad, "A phone's thread covers the tabs")
            XCUIDevice.shared.orientation = .landscapeLeft
            defer { XCUIDevice.shared.orientation = .portrait }
        #endif
        try begin()
        listed("Fix the flaky checkout test").tap()
        expectThread("Fix the flaky checkout test", "It doesn't open")
        choose(tab: "Coordinators")
        expect(app.staticTexts["No thread open"].firstMatch, "Another tab has the thread, too")
        choose(tab: "Search")
        expectThread("Fix the flaky checkout test", "The tab forgot its thread")
        expect(messageBox, "The thread comes back without its page")
    }

    #if os(iOS)
        /// The tab built first once stood lower than the others.
        func testHasItsButtonsAtOneHeightInEveryTab() throws {
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom != .pad, "A phone's tabs are at the bottom")
            XCUIDevice.shared.orientation = .landscapeLeft
            defer { XCUIDevice.shared.orientation = .portrait }
            try begin(at: "Inbox", having: .queue)
            expect(app.descendants(matching: .any)["card"].firstMatch, "There's no card")
            let height = app.buttons["person"].firstMatch.frame.minY
            for tab in ["Active", "Coordinators", "Search"] {
                choose(tab: tab)
                expect(app.navigationBars[tab].firstMatch, "“\(tab)” doesn't open")
                XCTAssertTrue(
                    until {
                        let button = app.buttons.matching(identifier: "person")
                            .allElementsBoundByIndex.first(where: \.isHittable)
                        return button.map { abs($0.frame.minY - height) < 1 } ?? false
                    }, "The buttons of “\(tab)” aren't where the Inbox has them")
            }
        }
    #endif
}
