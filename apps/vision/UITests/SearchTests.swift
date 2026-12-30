import XCTest

/// The search tab, against what stand-in-search.mjs has to be found.
extension SmokeTests {
    var findings: XCUIElement {
        app.collectionViews.matching(identifier: "findings").firstMatch
    }

    func finding(_ title: String) -> XCUIElement {
        findings.cells.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
    }

    func search(for text: String) {
        let field = app.searchFields.firstMatch
        expect(field, "There's no field to search in")
        field.tap()
        XCTAssertTrue(
            until { field.value(forKey: "hasKeyboardFocus") as? Bool == true }, "It has no focus")
        // The return key puts the keyboard away.
        field.typeText(text + "\n")
    }

    func testListsAllThreadsByDay() throws {
        try begin()
        let today = app.staticTexts["Today"].firstMatch
        expect(today, "There's no heading for the day")
        // There are more than 200 in all.
        let count = app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]{1,2} threads'"))
        expect(count.firstMatch, "It doesn't say how many threads the day has")
        let total = app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]{3,} threads'"))
        XCTAssertFalse(total.firstMatch.exists, "A day has the count of all threads")
        // Settled long ago, so the first page has none of it.
        _ = listed("Sort the paint colors")
        choose(scope: "Snoozed")
        expect(thread("Try the new checkout"), "The snoozed thread isn't listed", within: 5)
        XCTAssertTrue(app.staticTexts["1 snoozed"].firstMatch.exists)
        XCTAssertFalse(thread("Sort the paint colors").exists)
    }

    func testFindsThingsOfEveryKind() throws {
        try begin(at: "Work")
        // Files open with the latest thread of their project, and of those with a
        // page the stand-in server's are older than the ones only it knows.
        _ = try ask("latest/\(DemoThread.toggle.id)", Data())
        choose(tab: "Search")
        XCTAssertTrue(
            until(within: 25) {
                guard let latest = thread("Add a dark mode toggle").place,
                    let next = thread("Webshop Coordinator").place
                else { return false }
                return latest.minY < next.minY
            }, "The latest thread isn't the first")
        search(for: "dark")
        for title in ["Add a dark mode toggle", "Add a dark mode toggle to the settings"] {
            expect(finding(title), "“\(title)” isn't found", within: 10)
        }
        XCTAssertTrue(app.buttons["This week"].firstMatch.exists, "Nothing narrows it down")
        reach(finding("Mail in the dark theme"), in: findings)
        let pull = finding("Mail in the dark theme")
        XCTAssertTrue(pull.label.contains("Pull request 142, merged"), pull.label)
        reach(finding("dark.css"), in: findings)
        finding("dark.css").tap()
        expectThread("Add a dark mode toggle", "The file's thread didn't open")
        expect(line("Line 1: :root"), "The file doesn't show")
    }

    private func element(_ beginning: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", beginning)).firstMatch
    }

    /// Takes the token out of it.
    private func empty(_ field: XCUIElement) {
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2))
    }
}
