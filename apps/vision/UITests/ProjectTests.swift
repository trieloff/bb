import XCTest

/// The projects without a coordinator, and how they come by one.
extension SmokeTests {
    private func project(_ name: String) -> XCUIElement {
        app.buttons.matching(
            NSPredicate(format: "identifier == 'project-row' AND label BEGINSWITH %@", name)
        ).firstMatch
    }

    private func reach(_ row: XCUIElement, _ name: String) {
        showList()
        _ = listed(row, name)
    }

    /// The choice of a project for a new thread.
    private func choice(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "project")[name].firstMatch
    }

    /// Beside the list there's a thread as well, with a box of its own behind the sheet.
    private var send: XCUIElement {
        let buttons = app.buttons.matching(identifier: "send-message")
        return buttons.allElementsBoundByIndex.first { $0.isHittable } ?? buttons.firstMatch
    }

    func testListsTheProjectsWithoutACoordinator() throws {
        try begin(at: "Projects")
        let garden = project("Garden planner")
        reach(garden, "Garden planner")
        XCTAssertTrue(garden.label.contains("example/garden"), garden.label)
        // Those with an archived repository are folded away.
        let old = project("Old blog")
        let fold = app.buttons["archived-projects"].firstMatch
        reach(fold, "Archived projects")
        XCTAssertFalse(old.exists, "The archived project shows")
        fold.rest()
        fold.tap()
        reach(old, "Old blog")
        XCTAssertFalse(project("Kites").exists, "Webshop's coordinator looks after it already")
        reach(fold, "Archived projects")
        fold.rest()
        fold.tap()
        XCTAssertTrue(old.goes(), "It doesn't fold")
    }

    func testStartsACoordinator() throws {
        try begin(at: "Projects")
        reach(project("Garden planner"), "Garden planner")
        project("Garden planner").tap()
        expect(choice("Garden planner"), "It isn't the page for a new thread")
        XCTAssertTrue(until { choice("Garden planner").isSelected }, "Another project is chosen")
        let option = app.buttons["coordinator"].firstMatch
        expect(option, "It can't have a coordinator")
        XCTAssertFalse(send.isEnabled, "There's nothing to send yet")
        option.tap()

        let brief = app.buttons["brief"].firstMatch
        expect(brief, "The brief isn't there to read", within: 5)
        brief.rest()
        brief.tap()
        let text = app.textViews["brief-text"].firstMatch
        expect(text, "The brief doesn't open", within: 5)
        XCTAssertEqual(text.value as? String, "You look after Garden planner.")
        app.buttons["close-brief"].firstMatch.tap()
        XCTAssertTrue(text.goes(), "The brief stays open")

        XCTAssertTrue(until { send.isEnabled }, "The brief isn't enough to begin with")
        send.tap()
        expect(conversation, "The new thread doesn't open")
        let heard = try heard()
        XCTAssertTrue(heard.contains(#""began":"You look after Garden planner.""#), heard)
        XCTAssertTrue(heard.contains(#""title":"Garden planner Coordinator""#), heard)
        XCTAssertTrue(heard.contains(#""coordinator":"thr_demo00000003""#), heard)
    }

    func testShowsThePlaceChosenLast() throws {
        try begin()
        let begins = app.buttons["New thread"].firstMatch
        begins.tap()
        let place = app.buttons["Place"].firstMatch
        expect(place, "There's no place to choose")
        XCTAssertEqual(place.value as? String, "Working locally")
        place.rest()
        place.tap()
        expect(menuItem("New worktree"), "There's no other place", within: 5)
        chooseMenuItem("New worktree")
        XCTAssertTrue(until { place.value as? String == "New worktree" }, "It isn't chosen")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(place.goes(), "The page stays open")
        begins.rest()
        begins.tap()
        expect(place, "The page doesn't open again")
        XCTAssertTrue(until { place.value as? String == "New worktree" }, "The place is forgotten")
        let other = choice("storefront")
        expect(other, "There's no other project")
        other.tap()
        XCTAssertTrue(until { other.isSelected }, "It isn't chosen")
        XCTAssertTrue(until { place.value as? String == "New worktree" }, "It's only for one project")
    }

    func testChoosesAmongAllProjectsByName() throws {
        try begin(inACrowd: true)
        app.buttons["New thread"].firstMatch.tap()
        let all = app.buttons["All projects"].firstMatch
        expect(all, "There's no way to all projects")
        all.tap()
        expect(menuItem("Alder tools"), "They don't begin with A", within: 5)
        menuItem("Alder tools").rest()
        let first = ["Alder tools", "Aspen tools", "Basil tools", "Bramble tools"]
            .filter { menuItem($0).exists }
        XCTAssertGreaterThan(first.count, 2)
        let places = first.map { menuItem($0).frame.minY }
        XCTAssertEqual(places, places.sorted(), "They aren't in order")

        #if os(iOS)
            // The menu reaches beyond the screen, so a swipe over all of it would miss it.
            func middle(_ title: String) -> XCUICoordinate {
                let frame = menuItem(title).frame
                return app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: frame.midX, dy: frame.midY))
            }
            let (low, high) = (middle("Ember tools"), middle("Alder tools"))
            let last = menuItem("New project")
            step(atMost: 12, until: { last.exists && last.isHittable }) {
                low.press(forDuration: 0, thenDragTo: high, withVelocity: .fast, thenHoldForDuration: 0)
            }
            let end = ["Wren tools", "No project", "New project"].map { menuItem($0) }
            XCTAssertTrue(until { end.allSatisfy(\.exists) }, "The end isn't in view")
            // The app reads its lists every ten seconds.
            try change(.toggle, to: Pending(asks: ["question"]))
            XCTAssertFalse(last.goes(within: 11), "The menu goes back to its beginning")
            let bottom = end.map(\.frame.minY)
            XCTAssertEqual(bottom, bottom.sorted(), "What isn't a project doesn't come last")
            chooseMenuItem("Wren tools")
            XCTAssertTrue(until { choice("Wren tools").isSelected }, "It isn't chosen")
        #endif
    }

    #if os(iOS)
        /// Without the list it's for the project of what's in view, on an iPad as on an
        /// open iPhone Duo.
        func testAddsAThreadOnceTheProjectsAreHidden() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "The list hides the thread.")
            layDown()
            for fold in [5000.0, 0] {
                try begin(fold: fold)
                listed("Make the cart remember coupons").tap()
                expect(messageBox, "The thread doesn't open")
                choose(tab: "Projects")
                let adds = app.buttons["New project"].firstMatch
                expect(adds, "There's no way to add a project")
                app.buttons["Hide Sidebar"].firstMatch.tap()
                let begins = app.buttons["New thread"].firstMatch
                expect(begins, "There's no way to begin a thread", within: 5)
                XCTAssertTrue(adds.goes(), "It still adds a project")
                begins.rest()
                begins.tap()
                expect(choice("storefront"), "The projects don't show up")
                XCTAssertTrue(
                    until { choice("storefront").isSelected }, "Another project is chosen")
            }
        }
    #endif

    func testAddsAProject() throws {
        try begin(at: "Projects")
        expect(threads.cells.firstMatch, "The projects don't show up")
        app.buttons["New project"].firstMatch.tap()
        let sheet = app.navigationBars["New project"].firstMatch
        expect(sheet, "It doesn't ask for the folder", within: 5)
        expect(app.buttons["found-repository"].firstMatch, "No repository is offered", within: 5)
        app.buttons["Choose a folder"].firstMatch.tap()

        func folder(_ name: String) -> XCUIElement {
            app.buttons.matching(identifier: "folder")[name].firstMatch
        }
        expect(folder("notes"), "The folders don't show up", within: 5)
        let add = app.buttons["add-project"].firstMatch
        XCTAssertFalse(add.exists, "All of the person's files would be one")
        folder("notes").rest()
        folder("notes").tap()
        expect(app.navigationBars["notes"].firstMatch, "The folder doesn't open", within: 5)

        app.buttons["New folder"].firstMatch.tap()
        let name = app.alerts["New folder"].textFields.firstMatch
        expect(name, "It doesn't ask for the name", within: 5)
        name.tap()
        name.typeText("recipes")
        app.alerts.buttons["Create"].firstMatch.tap()
        expect(app.navigationBars["recipes"].firstMatch, "The new folder doesn't open", within: 5)
        add.rest()
        add.tap()

        // It goes on to a first thread there.
        expect(choice("recipes"), "The project isn't there")
        XCTAssertTrue(until { choice("recipes").isSelected }, "Another project is chosen")
        let heard = try heard()
        XCTAssertTrue(heard.contains(#""added":"recipes""#), heard)
        XCTAssertTrue(heard.contains("notes"), heard)
        app.buttons["Close"].firstMatch.tap()
        reach(project("recipes"), "recipes")
    }
}
