import XCTest

/// Going about between the four tabs.
extension SmokeTests {
    func testFindsAThreadByItsName() throws {
        try begin()
        expect(threads.cells.firstMatch, "The native list didn't load")
        let field = app.searchFields.firstMatch
        expect(field, "There's nowhere to type a name", within: 5)
        field.tap()
        field.typeText("flaky")
        XCTAssertTrue(
            thread("Add a dark mode toggle").goes(), "It lists what doesn't have the name")
        thread("Fix the flaky checkout test").tap()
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
}
