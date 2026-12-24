import XCTest

/// The page's dialogs, which the app shows its own way.
extension SmokeTests {
    private func open(_ item: String, of title: String) {
        listed(title).tap()
        expect(messageBox, "The thread didn't open")
        tap(.actions)
        expect(menuItem(item), "The menu has no “\(item)”", within: 5)
        menuItem(item).tap()
    }

    func testRenamesAThread() async throws {
        try launchConnected()
        open("Rename", of: "Speed up the search index")
        let alert = app.alerts["Rename thread"].firstMatch
        expect(alert, "It doesn't ask for the name", within: 5)
        let field = alert.textFields.firstMatch
        XCTAssertEqual(field.value as? String, "Speed up the search index")
        field.tap()
        field.typeText(" again")
        alert.buttons["Rename"].firstMatch.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5), "It stays open")
        try await Task.sleep(for: .seconds(1))
        let answers = try await heard()
        // The tap may have put the cursor between two words.
        XCTAssertTrue(answers.contains("thr_demo00000003") && answers.contains(" again"), answers)
        XCTAssertFalse(app.alerts.firstMatch.exists, "It comes back")
    }

    func testAsksBeforeItDeletes() throws {
        try launchConnected()
        open("Delete", of: "Fix the flaky checkout test")
        let alert = app.alerts["Delete thread?"].firstMatch
        expect(alert, "It doesn't ask", within: 5)
        let words = alert.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '1 child thread'"))
        XCTAssertTrue(words.firstMatch.exists, "It doesn't say what goes with it")
        XCTAssertTrue(alert.buttons["Delete"].exists)
        alert.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5), "It stays open")
        // The page's is gone as well, or this wouldn't open.
        tap(.actions)
        expect(menuItem("Copy link"), "The page still waits", within: 5)
    }

    func testPicksAFolderForAProject() throws {
        try launchConnected()
        expect(threads.cells.firstMatch, "The native list didn't load")
        app.buttons["New thread"].firstMatch.tap()
        let project = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Project'")
        ).firstMatch
        expect(project, "The line under the box doesn't show up")
        project.tap()
        let add = app.buttons["New project"].firstMatch
        expect(add, "The list has no way to add one", within: 5)
        add.tap()

        let sheet = app.navigationBars["Add project"].firstMatch
        expect(sheet, "The dialog doesn't show up", within: 5)
        func folder(_ name: String) -> XCUIElement { app.buttons[name].firstMatch }
        expect(folder("demo-app"), "The folders don't show up", within: 5)
        folder("demo-app").tap()
        expect(folder("docs"), "The folder doesn't open", within: 5)
        XCTAssertTrue(app.staticTexts["Project name: demo-app"].firstMatch.exists)
        folder("Go to parent folder").tap()
        expect(folder("notes"), "There's no way back up", within: 5)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "It stays open")
        expect(messageBox, "The page still waits", within: 5)
    }
}
