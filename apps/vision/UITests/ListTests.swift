import XCTest

/// The tabs Active and Coordinators, with as many threads as someone has who
/// uses bb all day.
extension SmokeTests {
    private func pick(_ title: String) { listed(title).tap() }

    func testListsWhatIsPinnedUnreadAndAtWork() throws {
        try begin(at: "Work", inACrowd: true)
        expect(thread("Weekly numbers"), "The pinned threads aren't on top")
        XCTAssertTrue(says("8:00", "Weekly numbers"), "It doesn't say when it's due")
        // Whatever there's to say of a thread, its row is as tall as the others.
        let heights = ["Weekly numbers", "Release 3.2", "Ideas for the shop", "Fix the login redirect"]
            .map { ((thread($0).place?.height ?? 0) * 2).rounded() / 2 }
        XCTAssertEqual(Set(heights).count, 1, "The rows differ: \(heights)")
        let news = listed("Fix the login redirect")
        XCTAssertTrue(
            says("Done. It was the old cookie name", "Fix the login redirect"),
            "The row doesn't say what the answer is")
        XCTAssertTrue(says("1 open pull request", "Fix the login redirect"))
        let working = thread("Search index, second pass")
        XCTAssertTrue(
            !working.exists || working.frame.minY > news.frame.maxY, "What works is above the news")
        _ = listed("Search index, second pass")
        XCTAssertTrue(
            says("Working, Reading the old index, Orchard", "Search index, second pass"),
            "The row doesn't say what the thread does, and for whom")
    }

    /// What was read stays as tall as it was, wherever it's listed, so nothing below it
    /// moves on the way back.
    func testKeepsItsRowsWhereTheyWere() throws {
        try begin(at: "Work", inACrowd: true)
        let titles = ["Weekly numbers", "Release 3.2", "Fix the login redirect", "New cart page"]
        for title in ["Weekly numbers", "Fix the login redirect"] {
            _ = listed(titles[0])
            XCTAssertTrue(says("Unread", title), "\(title) isn't unread")
            thread(titles[0]).rest()
            let places = titles.map { thread($0).place?.minY }
            _ = try ask("slow/900", Data())
            thread(title).tap()
            expectThread(title, "\(title) doesn't open")
            let id = title.lowercased().replacing(" ", with: "_")
            _ = try ask("read/thr_\(id)", Data())
            RunLoop.current.run(until: .now.addingTimeInterval(3))
            let back = app.buttons["BackButton"].firstMatch
            if back.exists { back.tap() } else { showList() }
            thread(titles[0]).rest()
            let hasMoved = until(within: 2.5) { titles.map { thread($0).place?.minY } != places }
            XCTAssertFalse(hasMoved, "The rows moved when \(title) was read")
            XCTAssertTrue(stopsSaying("Unread", title, atMost: 15), "\(title) is still unread")
            _ = try ask("slow/0", Data())
        }
    }

    func testReadsAllAndTakesItBack() throws {
        try begin(at: "Work", inACrowd: true)
        _ = listed("Fix the login redirect")
        app.buttons["Read all"].firstMatch.tap()
        expect(app.alerts["Mark 12 threads as read?"], "So many are read without asking", within: 5)
        app.alerts.buttons["Mark as read"].tap()
        XCTAssertTrue(thread("Fix the login redirect").goes(), "It's still unread")
        expect(app.buttons["Undo"], "Reading all can't be taken back", within: 5)
        let title = app.navigationBars.staticTexts["Work"].firstMatch
        XCTAssertFalse(
            title.exists && title.frame.intersects(app.buttons["Undo"].firstMatch.frame.insetBy(dx: -120, dy: 0)),
            "What was done lies over the title")
        app.buttons["Undo"].firstMatch.tap()
        _ = listed("Fix the login redirect")
    }

    private var openThisWeek: XCUIElement {
        app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "\\d+ open, .* a week ago")
        ).firstMatch
    }

    func testListsCoordinatorsWithTheirProjects() throws {
        // The offer to unpin has the place of the Inbox's title.
        try begin(at: "Projects", undoTime: 2, inACrowd: true)
        expect(openThisWeek, "It isn't said how much is open")
        XCTAssertTrue(says("Question, Working", "Harbor Coordinator"))
        XCTAssertTrue(says("Web shop, 5 open pull requests", "Harbor Coordinator"))
        XCTAssertLessThan(
            thread("Harbor Coordinator").frame.minY, thread("Cedar Coordinator").frame.minY,
            "What waits for longest isn't first")
        XCTAssertTrue(threads.staticTexts["For you"].firstMatch.exists, "The group has no name")

        // Apple Vision Pro shows a tab's badge, but doesn't say what's in it.
        #if os(iOS)
            XCTAssertTrue(
                until { (tabButton("Projects").value as? String)?.hasPrefix("4") == true },
                "The tab doesn't count the unread ones")
        #endif

        // Those that need nobody are only names.
        _ = listed(name("Moss"), "Moss")
        XCTAssertTrue(
            (name("Moss").value as? String)?.contains("Unread") == true, "One with news doesn't say so")
        name("Moss").press(forDuration: 0.8)
        expect(menuItem("Pin"), "The name has no menu", within: 5)
        chooseMenuItem("Pin")
        showTopOfList()
        expect(card("Moss"), "It isn't a card", within: 5)

        app.buttons["1 open question"].firstMatch.tap()
        expect(app.navigationBars["Inbox"].firstMatch, "The questions don't lead to the Inbox")
    }

    // MARK: - Pinned coordinators

    private func coordinators(_ names: [String]) -> [String] {
        names.map { "thr_coord_\($0.lowercased())" }
    }

    /// The cards' names, in their order.
    private var cards: [String] {
        threads.buttons.matching(identifier: "pinned").allElementsBoundByIndex.compactMap(\.placedName)
            .sorted { ($0.place.minY.rounded(), $0.place.minX) < ($1.place.minY.rounded(), $1.place.minX) }
            .map(\.name)
    }

    /// One that needs nobody.
    private func name(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "coordinator-name")["\(name) Coordinator"].firstMatch
    }

    private func card(_ name: String) -> XCUIElement {
        threads.buttons.matching(identifier: "pinned")["\(name) Coordinator"].firstMatch
    }

    func testPinsCoordinatorsAsCards() throws {
        // The offer to pin it again has the place of the thread's title.
        try begin(at: "Projects", undoTime: 1, inACrowd: true, pinning: coordinators(["Cedar"]))
        expect(card("Cedar"), "There are no cards")
        choose("Pin", for: "Harbor Coordinator")
        expect(card("Harbor"), "It isn't a card", within: 5)
        XCTAssertTrue(thread("Harbor Coordinator").goes(), "It's in the list as well")
        XCTAssertTrue(until { cards == ["Harbor", "Cedar"] }, "\(cards)")
        XCTAssertTrue(
            until {
                (card("Harbor").value as? String)?.hasPrefix(
                    "Question, Working, Dark theme waits for a color, Web shop") == true
            }, "The card doesn't say what the row did")

        card("Harbor").rest()
        card("Harbor").press(forDuration: 0.8)
        expect(menuItem("Unpin"), "The card has no menu", within: 5)
        chooseMenuItem("Unpin")
        XCTAssertTrue(card("Harbor").goes(), "It stays a card")
        expect(thread("Harbor Coordinator"), "It isn't back in the list", within: 5)
        card("Cedar").tap()
        expectThread("Cedar Coordinator", "Its card doesn't open it")
    }

    // The hands of Apple Vision Pro can't. `PinOrderTests` has what a drop does.
    #if !os(visionOS)
        func testKeepsWhatIsDragged() throws {
            try begin(at: "Projects", inACrowd: true, pinning: coordinators(["Harbor", "Cedar"]))
            expect(card("Harbor"), "There are no cards")
            drag(card("Harbor"), to: thread("Quill Coordinator"))
            XCTAssertFalse(until(within: 1) { cards != ["Harbor", "Cedar"] }, "Let go elsewhere: \(cards)")
            XCTAssertFalse(try heard().contains(#""after""#), "Let go elsewhere, and the server heard of it")

            drag(thread("Quill Coordinator"), to: card("Cedar"))
            XCTAssertTrue(until { cards == ["Harbor", "Quill", "Cedar"] }, "\(cards)")
            XCTAssertTrue(try until { try heard().contains(#""before":"thr_coord_cedar""#) }, "It isn't saved")

            drag(card("Harbor"), to: card("Quill"))
            XCTAssertTrue(until { cards == ["Quill", "Harbor", "Cedar"] }, "\(cards)")
            XCTAssertTrue(try until { try heard().contains(#""after":"thr_coord_quill""#) }, "It isn't saved")
        }

        private func drag(_ element: XCUIElement, to other: XCUIElement) {
            element.press(
                forDuration: 0.6, thenDragTo: other, withVelocity: .slow, thenHoldForDuration: 0.6)
        }
    #endif

    /// Asks the stand-in server while the test goes on.
    func ask(_ place: String, after delay: Double) throws {
        let url = try XCTUnwrap(URL(string: try address("BB_SERVER") + "/stand-in/" + place))
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            URLSession.shared.dataTask(with: request).resume()
        }
    }

    func testActsOnSeveralThreads() throws {
        try begin(at: "Work", inACrowd: true)
        choose("Select", for: "Fix the login redirect")
        expect(app.staticTexts["1 selected"].firstMatch, "It isn't selected", within: 5)
        pick("New cart page")
        expect(app.staticTexts["2 selected"].firstMatch, "A tap doesn't select", within: 5)
        // Not a button to every device, as it opens a menu.
        app.descendants(matching: .any)["More"].firstMatch.tap()
        expect(menuItem("Delete 2…"), "Several can't be deleted", within: 5)
        chooseMenuItem("Delete 2…")
        expect(app.alerts["Delete 2 threads?"], "Deleting several doesn't ask first", within: 5)
        app.alerts.buttons["Cancel"].tap()
        app.buttons["Read"].firstMatch.tap()
        XCTAssertTrue(thread("New cart page").goes(), "They're still unread")
        XCTAssertFalse(app.staticTexts["2 selected"].exists, "It goes on selecting")
        app.buttons["Undo"].firstMatch.tap()
        _ = listed("New cart page")
    }
}

extension XCUIElement {
    /// A coordinator's name on its card, and where that is.
    fileprivate var placedName: (name: String, place: CGRect)? {
        guard let card = seen else { return nil }
        return (card.label.replacing(" Coordinator", with: ""), card.frame)
    }
}
