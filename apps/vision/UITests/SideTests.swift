import XCTest

/// What a thread has open beside it.
extension SmokeTests {
    /// The one of the sidebar, as the thread has a bar of its own.
    private var side: XCUIElement {
        app.descendants(matching: .any)["right-sidebar"].firstMatch
    }

    /// A bar of Apple Vision Pro only has the words of a menu.
    var opener: XCUIElement {
        side.buttons.matching(NSPredicate(format: "identifier == 'side-open' OR label == 'Open'"))
            .firstMatch
    }

    private func row(_ title: String) -> XCUIElement {
        side.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    func line(_ words: String) -> XCUIElement {
        side.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch
    }

    private func openRow(_ title: String) {
        let row = row(title)
        expect(row, "There's no “\(title)”", within: 5)
        reach(row, in: side)
        row.tap()
    }

    private func goBack() {
        let back = side.buttons["BackButton"].firstMatch
        expect(back, "There's no way back", within: 5)
        back.tap()
    }

    /// The menu of a tab's title.
    private func openTitle(_ title: String) {
        let button = row(title)
        expect(button, "Its title isn't there", within: 5)
        button.tap()
    }

    func testOpensAWebPageBesideTheThread() throws {
        layDown()
        try begin(in: .toggle)
        expect(messageBox, "The thread didn't open")
        openDetails()
        expect(opener, "There's nothing to open more with", within: 5)
        opener.tap()
        expect(menuItem("Web page…"), "The menu has no web page", within: 5)
        menuItem("Web page…").tap()
        let field = app.alerts.textFields.firstMatch
        expect(field, "It doesn't ask for the address", within: 5)
        field.typeText("localhost:9/lamps")
        app.alerts.buttons["Open"].tap()
        expect(row("localhost"), "The page has no tab", within: 10)
    }

    func testShowsAThreadsFilesAndChanges() throws {
        layDown()
        try begin(in: .toggle)
        expect(messageBox, "The thread didn't open")
        openDetails()
        openRow("dark-mode.md")
        expect(side.staticTexts["Dark mode"].firstMatch, "The file doesn't show", within: 5)
        openTitle("dark-mode.md")
        menuItem("Source").tap()
        expect(line("Line 6: # Dark mode"), "It doesn't show as written")
        goBack()
        expect(details, "The details don't come back", within: 5)

        openRow("12 files")
        openRow("theme.ts")
        expect(line("Line 11, added:   useEffect"), "It doesn't say what changed")
    }

    func testShowsAPageFromAFile() throws {
        layDown()
        try begin(in: .toggle)
        expect(messageBox, "The thread didn't open")
        openDetails()
        expect(row("theme.ts"), "The thread's tabs aren't there", within: 5)
        _ = try ask("open/\(DemoThread.toggle.id)/docs/contrast.html", Data())
        openRow("contrast.html")
        let page = side.webViews.firstMatch
        expect(page.staticTexts["Contrast report"].firstMatch, "The page doesn't show")
        expect(page.staticTexts["Light 16.1, dark 14.9"].firstMatch, "Its script doesn't run", within: 5)
        openTitle("contrast.html")
        menuItem("Source").tap()
        expect(line("Line 1: <!doctype html>"), "It doesn't show as written")
        openTitle("contrast.html")
        menuItem("Source").tap()
        let link = page.links["Read the guide"].firstMatch
        expect(link, "The page doesn't come back", within: 5)
        // On Apple Vision Pro, XCTest doesn't find where to tap inside a frame.
        link.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        expect(side.staticTexts["Dark mode"].firstMatch, "Its link doesn't open the file", within: 5)
    }

    func testMaximizesWhatIsOpen() throws {
        #if os(iOS)
            try XCTSkipIf(
                UIDevice.current.userInterfaceIdiom == .phone, "A sheet is as wide as the window.")
        #endif
        layDown()
        try begin(in: .toggle)
        expect(messageBox, "The thread didn't open")
        openDetails()
        let width = side.frame.width
        let size = side.buttons["side-maximize"].firstMatch
        XCTAssertFalse(size.exists, "The details themselves have use for it")
        openRow("dark-mode.md")
        expect(size, "It can't be made bigger", within: 5)
        size.tap()
        XCTAssertTrue(until { side.frame.width > width * 2.4 }, "It has \(side.frame.width) pt")
        #if os(iOS)
            // XCTest finds it on Apple Vision Pro, where it's as clear as glass.
            XCTAssertFalse(messageBox.isHittable, "The thread is over it")
        #endif
        side.rest()
        size.tap()
        XCTAssertTrue(until { abs(side.frame.width - width) < 2 }, "It stays that big")
        XCTAssertTrue(until { messageBox.isHittable }, "The thread doesn't come back")

        size.tap()
        XCTAssertTrue(until { side.frame.width > width * 2.4 })
        side.rest()
        goBack()
        expect(details, "The details don't come back", within: 5)
        XCTAssertTrue(until { abs(side.frame.width - width) < 2 }, "The details are that big")
    }

    func testHasTheAddressOfAServer() throws {
        layDown()
        try begin(in: .toggle, waitingWith: Pending(rows: ["shared"]))
        expect(messageBox, "The thread didn't open")
        openDetails()
        let server = row("Port 4631")
        expect(server, "The server it shared isn't there", within: 5)
        XCTAssertTrue(server.label.contains("demo--4631.example.com"), server.label)
        XCTAssertFalse(row("Port 5173").exists, "One of another thread is there too")
    }

    func testOpensItsSessionInRex() throws {
        layDown()
        try begin(in: .toggle)
        expect(messageBox, "The thread didn't open")
        openDetails()
        expect(opener, "There's nothing to open", within: 5)
        opener.tap()
        chooseMenuItem("Terminal")
        let link = #""opened":"rex://session/session:\#(DemoThread.toggle.id)""#
        XCTAssertTrue(until { (try? heard().contains(link)) == true }, "Rex doesn't open")
        XCTAssertTrue(details.exists, "Something else opens too")
    }

    func testOpensAndClosesTabs() throws {
        layDown()
        try begin(in: .toggle)
        expect(messageBox, "The thread didn't open")
        openDetails()
        expect(row("theme.ts"), "The thread's tabs aren't there", within: 5)
        _ = try ask("open/\(DemoThread.toggle.id)/package.json", Data())
        expect(row("package.json"), "What another window opened isn't there", within: 5)
        let close = side.buttons["Close package.json"].firstMatch
        reach(close, in: side)
        close.tap()
        XCTAssertTrue(row("package.json").goes(), "It stays open")

        opener.tap()
        expect(menuItem("Info"), "There's nothing to open", within: 5)
        chooseMenuItem("Info")
        // The page shows this alone.
        expect(side.webViews.staticTexts["Project"].firstMatch, "The page doesn't show it")
        XCTAssertFalse(
            side.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Open new tab'")).firstMatch.exists,
            "The page's own tabs show")
    }
}
