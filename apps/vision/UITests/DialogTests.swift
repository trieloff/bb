import XCTest

/// The page's dialogs, which the app shows its own way.
extension SmokeTests {
    private func open(_ item: String, of thread: DemoThread) throws {
        try begin(in: thread)
        expect(messageBox, "The thread didn't open")
        threadActions.tap()
        expect(menuItem(item), "The menu has no “\(item)”", within: 5)
        chooseMenuItem(item)
    }

    func testRenamesAThread() throws {
        try open("Rename", of: .search)
        let alert = app.alerts["Rename thread"].firstMatch
        expect(alert, "It doesn't ask for the name", within: 5)
        let field = alert.textFields.firstMatch
        XCTAssertEqual(field.value as? String, "Speed up the search index")
        field.tap()
        field.typeText(" again")
        alert.buttons["Rename"].firstMatch.tap()
        XCTAssertTrue(alert.goes(), "It stays open")
        // The tap may have put the cursor between two words.
        var answers = ""
        let isRenamed = try until {
            answers = try heard()
            return answers.contains(DemoThread.search.id) && answers.contains(" again")
        }
        XCTAssertTrue(isRenamed, answers)
        sleep(1)
        XCTAssertFalse(app.alerts.firstMatch.exists, "It comes back")
    }

    func testAsksBeforeItDeletes() throws {
        try open("Delete", of: .checkout)
        let alert = app.alerts["Delete thread?"].firstMatch
        expect(alert, "It doesn't ask", within: 5)
        let words = alert.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '1 child thread'"))
        XCTAssertTrue(words.firstMatch.exists, "It doesn't say what goes with it")
        XCTAssertTrue(alert.buttons["Delete"].exists)
        alert.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(alert.goes(), "It stays open")
        // The page's is gone as well, or this wouldn't open.
        threadActions.tap()
        expect(menuItem("Copy link"), "The page still waits", within: 5)
    }

    func testPicksAFolderForAProject() throws {
        try begin()
        expect(threads.cells.firstMatch, "The native list didn't load")
        app.buttons["New thread"].firstMatch.tap()
        let all = app.buttons["All projects"].firstMatch
        expect(all, "The projects don't show up")
        all.tap()
        let add = app.buttons["New project"].firstMatch
        expect(add, "The list has no way to add one", within: 5)
        add.tap()

        let sheet = app.navigationBars["Add project"].firstMatch
        expect(sheet, "The dialog doesn't show up", within: 5)
        // Projects behind the sheet may have the same names.
        func folder(_ name: String) -> XCUIElement {
            app.buttons.matching(
                NSPredicate(format: "label == %@ AND identifier != 'project'", name)
            ).firstMatch
        }
        expect(folder("demo-app"), "The folders don't show up", within: 5)
        folder("demo-app").tap()
        expect(folder("docs"), "The folder doesn't open", within: 5)
        XCTAssertTrue(app.staticTexts["Project name: demo-app"].firstMatch.exists)
        folder("Go to parent folder").tap()
        expect(folder("notes"), "There's no way back up", within: 5)
        let drive = app.buttons["Drive"].firstMatch
        expect(drive, "There's no way to another drive", within: 5)
        drive.tap()
        let backup = menuItem("/media/backup")
        expect(backup, "The drives don't show up", within: 5)
        chooseMenuItem("/media/backup")
        expect(folder("photos"), "The other drive doesn't open", within: 5)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(sheet.goes(), "It stays open")
        expect(messageBox, "The page still waits", within: 5)
    }
}
