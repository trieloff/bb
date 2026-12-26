import XCTest

/// What a thread has open beside it.
extension SmokeTests {
    /// The one of the sidebar, as the thread has a bar of its own.
    private var side: XCUIElement {
        app.descendants(matching: .any)["right-sidebar"].firstMatch
    }

    /// A bar of Apple Vision Pro only has the words of a menu.
    var plus: XCUIElement {
        side.buttons.matching(NSPredicate(format: "identifier == 'side-open' OR label == 'Open'"))
            .firstMatch
    }

    private func row(_ title: String) -> XCUIElement {
        side.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    private func line(_ words: String) -> XCUIElement {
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

    func testShowsAThreadsFilesAndChanges() throws {
        layDown()
        try begin(in: .toggle)
        expect(messageBox, "The thread didn't open")
        openDetails()
        openRow("dark-mode.md")
        expect(side.staticTexts["Dark mode"].firstMatch, "The file doesn't show", within: 5)
        openTitle("dark-mode.md")
        menuItem("Source").tap()
        expect(line("Line 1: # Dark mode"), "It doesn't show as written")
        goBack()
        expect(details, "The details don't come back", within: 5)

        openRow("12 files")
        openRow("theme.ts")
        expect(line("Line 11, added:   useEffect"), "It doesn't say what changed")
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

        plus.tap()
        expect(menuItem("Info"), "There's nothing to open", within: 5)
        chooseMenuItem("Info")
        // The page shows this alone.
        expect(side.webViews.staticTexts["Project"].firstMatch, "The page doesn't show it")
        XCTAssertFalse(
            side.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Open new tab'")).firstMatch.exists,
            "The page's own tabs show")
    }
}
