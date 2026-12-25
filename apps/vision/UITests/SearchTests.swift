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
        let count = app.staticTexts.matching(NSPredicate(format: "label MATCHES '2[0-9]{2} threads'"))
        expect(count.firstMatch, "It doesn't say how many threads there are")
        // Settled long ago, so the first page has none of it.
        _ = listed("Sort the paint colors")
        choose(scope: "Snoozed")
        expect(thread("Try the new checkout"), "The snoozed thread isn't listed", within: 5)
        XCTAssertTrue(app.staticTexts["1 snoozed"].firstMatch.exists)
        XCTAssertFalse(thread("Sort the paint colors").exists)
    }

    func testFindsThingsOfEveryKind() throws {
        try begin(at: "Active")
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
        expect(
            app.webViews.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS 'dark.css'")
            ).firstMatch, "The page doesn't show the file")
    }

    func testShowsWhatIsThereWhileGitHubIsSlow() throws {
        try begin()
        search(for: "theme")
        expect(finding("Dark theme for mail"), "The threads wait for GitHub", within: 3)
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
        expect(app.staticTexts["Nothing with “coupons”"].firstMatch, "It doesn't say so", within: 10)
        app.buttons["Search everywhere"].firstMatch.tap()
        expect(finding("Make the cart remember coupons"), "It isn't found again", within: 10)
        app.buttons["In storefront"].firstMatch.tap()
        XCTAssertTrue(app.buttons["In storefront"].goes(), "The project is offered again")
        expect(finding("coupons.ts"), "The project's files aren't found", within: 10)
    }

    #if os(iOS)
        func testGoesToTheFieldWithTheKeyboard() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "Few have a keyboard with a phone.")
            for key in ["f", "k"] {
                try begin(at: "Active")
                app.typeKey(key, modifierFlags: .command)
                let field = app.searchFields.firstMatch
                expect(field, "⌘\(key) doesn't lead to the search", within: 5)
                XCTAssertTrue(
                    until { field.value(forKey: "hasKeyboardFocus") as? Bool == true },
                    "⌘\(key) doesn't go into the field")
            }
        }
    #endif
}
