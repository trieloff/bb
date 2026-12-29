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

    func testShowsWhatIsThereWhileGitHubIsSlow() throws {
        try begin()
        search(for: "theme")
        XCTAssertTrue(
            until(atMost: 3) { finding("Dark theme for mail").exists }, "The threads wait for GitHub")
        let remark = findings.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH 'Not all repositories'")
        ).firstMatch
        reach(remark, in: findings)
        expect(remark, "It doesn't say that something is missing")
        XCTAssertTrue(finding("Pull request 233").exists, "What did come isn't shown")
        app.buttons["Search again"].firstMatch.tap()
        expect(finding("Pull request 142"), "The rest doesn't come")
        XCTAssertTrue(remark.goes(), "It still says that something is missing")
    }

    func testNarrowsASearchDownAndWidensItAgain() throws {
        try begin()
        search(for: "coupons")
        expect(finding("Make the cart remember coupons"), "It isn't found", within: 10)
        choose(scope: "Settled")
        expect(app.staticTexts["No results"].firstMatch, "It doesn't say so", within: 10)
        app.buttons["Search everywhere"].firstMatch.tap()
        expect(finding("Make the cart remember coupons"), "It isn't found again", within: 10)
        app.buttons["In storefront"].firstMatch.tap()
        XCTAssertTrue(app.buttons["In storefront"].goes(), "The project is offered again")
        expect(finding("coupons.ts"), "The project's files aren't found", within: 10)
    }

    func testHasAnAgentLookForWhatIsNotFound() throws {
        try begin()
        search(for: "zebra")
        expect(app.staticTexts["No results"].firstMatch, "Something is found", within: 10)
        app.buttons["Ask an agent"].firstMatch.tap()
        XCTAssertTrue(
            until(within: 10) { messageBox.exists && messageBox.label.contains(DemoThread.search.title) },
            "The agent's thread doesn't open")
        XCTAssertTrue(try heard().contains("Find this in bb: “zebra”"), (try? heard()) ?? "")
        for part in [#""projectId":"proj_personal""#, #""permissionMode":"accept-edits""#] {
            XCTAssertTrue(try heard().contains(part), (try? heard()) ?? "")
        }
    }

    /// Goes into the field without writing anything.
    private func enterField() -> XCUIElement {
        let field = app.searchFields.firstMatch
        expect(field, "There's no field to search in")
        field.tap()
        XCTAssertTrue(
            until { field.value(forKey: "hasKeyboardFocus") as? Bool == true }, "It has no focus")
        return field
    }

    private func element(_ beginning: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", beginning)).firstMatch
    }

    func testListsTheThreadsOfATopic() throws {
        try begin()
        _ = app.staticTexts["Today"].firstMatch.comes(within: 10)
        choose(scope: "Snoozed")
        let field = enterField()
        let topic = element("Dark theme, 7 threads, 2 projects, more than last week")
        expect(topic, "What rises isn't there", within: 10)
        XCTAssertTrue(app.staticTexts["Rising"].firstMatch.exists)
        topic.tap()
        XCTAssertTrue(topic.goes(), "It's still offered")
        let other = thread(DemoThread.checkout.title)
        XCTAssertTrue(until(within: 10) { !other.exists }, "Another one is listed")
        // Settled so long ago that it's on the third page of all.
        _ = listed("Dark theme for mail, part 26")
        XCTAssertFalse(thread("Sort the paint colors").exists, "Another one is listed")
        #if os(iOS)
            let button = app.buttons["Without “Dark theme”"].firstMatch
            if button.exists { button.tap() } else { empty(field) }
        #else
            empty(field)
        #endif
        // One near the top, as the field's suggestions may lie over the list.
        expect(thread("Review the release notes"), "The others don't come back", within: 10)
    }

    /// Takes the token out of it.
    private func empty(_ field: XCUIElement) {
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2))
    }

    func testCompletesWhatIsTyped() throws {
        try begin()
        let field = enterField()
        field.typeText("dark")
        // Just after the app's start they may come later than the threads, and are left out.
        if !element("dark mode, 3 threads").comes(within: 3) {
            field.typeText(XCUIKeyboardKey.delete.rawValue + "k")
        }
        expect(element("dark mode, 3 threads"), "Nothing is suggested", within: 10)
        XCTAssertTrue(element("Dark theme, 7 threads").exists, "The topic isn't suggested")
        XCTAssertTrue(finding("Dark theme for mail").exists, "What was found waits")
        element("dark mode, 3 threads").tap()
        XCTAssertTrue(element("dark mode, 3 threads").goes(), "It's still suggested")
        XCTAssertEqual(field.value as? String, "dark mode")
        expect(finding("Add a dark mode toggle"), "It doesn't search for it", within: 10)
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 9))
        let last = element("dark mode")
        expect(last, "It isn't among the last searches", within: 10)
        last.tap()
        expect(finding("Add a dark mode toggle"), "It doesn't search for it again", within: 10)
    }

    func testDoesWithoutTopics() throws {
        try begin(having: .none)
        let field = enterField()
        XCTAssertFalse(app.staticTexts["Rising"].firstMatch.comes(within: 1))
        field.typeText("dark")
        expect(finding("Dark theme for mail"), "It isn't found", within: 10)
        XCTAssertFalse(app.staticTexts["Suggestions"].firstMatch.exists)
    }

    #if os(iOS)
        func testGoesToTheFieldWithTheKeyboard() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "Few have a keyboard with a phone.")
            try XCTSkipIf(hasQuit, "The first keys don't get to an app begun again.")
            try begin(at: "Work")
            threads.firstMatch.rest()
            app.typeKey("f", modifierFlags: .command)
            let field = app.searchFields.firstMatch
            expect(field, "⌘F doesn't lead to the search", within: 5)
            XCTAssertTrue(
                until { field.value(forKey: "hasKeyboardFocus") as? Bool == true },
                "⌘F doesn't go into the field")
        }
    #endif
}
