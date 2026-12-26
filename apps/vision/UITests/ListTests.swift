import XCTest

/// The tabs Active and Coordinators, with as many threads as someone has who
/// uses bb all day.
extension SmokeTests {
    private func pick(_ title: String) { listed(title).tap() }

    func testListsWhatIsPinnedUnreadAndBusy() throws {
        try begin(at: "Active", inACrowd: true)
        expect(thread("Weekly numbers"), "The pinned threads aren't on top")
        XCTAssertTrue(says("8:00", "Weekly numbers"), "It doesn't say when it's due")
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
        _ = listed("Load test for the sale")
    }

    /// What was read stays as tall as it was, wherever it's listed, so nothing below it
    /// moves on the way back.
    func testKeepsItsRowsWhereTheyWere() throws {
        try begin(at: "Active", inACrowd: true)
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
            XCTAssertTrue(stopsSaying("Unread", title), "\(title) is still unread")
            _ = try ask("slow/0", Data())
        }
    }

    /// What goes on in a thread is a number in its row, and the same large in its details.
    func testCountsWhatGoesOnInAThread() throws {
        try begin(at: "Active", inACrowd: true)
        _ = listed("Release 3.2")
        let numbers = ["1 open decision", "1 working thread", "1 queued message", "1 job"]
        for number in numbers {
            XCTAssertTrue(says(number, "Release 3.2"), "The row doesn't say \(number)")
        }
        thread("Release 3.2").tap()
        expectThread("Release 3.2", "It doesn't open")
        openDetails()
        let sum = app.descendants(matching: .any)["details-summary"].firstMatch
        expect(sum, "The details have no numbers")
        for number in numbers {
            expect(
                sum.descendants(matching: .any)[number].firstMatch, "The details don't say \(number)",
                within: 5)
        }
    }

    /// Whatever there's to say of a thread, its row is as tall as the others.
    func testGivesEachRowTheSameRoom() throws {
        try begin(at: "Active", inACrowd: true)
        _ = listed("Weekly numbers")
        let rows = ["Weekly numbers", "Release 3.2", "Ideas for the shop", "Fix the login redirect"]
        XCTAssertTrue(says("Orders are up", "Weekly numbers"))
        let heights = rows.map { ((thread($0).place?.height ?? 0) * 2).rounded() / 2 }
        XCTAssertGreaterThan(heights[0], 0)
        XCTAssertEqual(Set(heights).count, 1, "The rows differ: \(heights)")
    }

    func testReadsAllAndTakesItBack() throws {
        try begin(at: "Active", inACrowd: true)
        _ = listed("Fix the login redirect")
        app.buttons["Read all"].firstMatch.tap()
        expect(app.alerts["Mark 12 threads as read?"], "So many are read without asking", within: 5)
        app.alerts.buttons["Mark as read"].tap()
        XCTAssertTrue(thread("Fix the login redirect").goes(), "It's still unread")
        expect(app.buttons["Undo"], "Reading all can't be taken back", within: 5)
        app.buttons["Undo"].firstMatch.tap()
        _ = listed("Fix the login redirect")
    }

    func testListsCoordinatorsWithTheirProjects() throws {
        try begin(at: "Coordinators", inACrowd: true)
        expect(app.staticTexts["45 coordinators, 9 at work"].firstMatch, "They aren't counted")
        XCTAssertTrue(
            says(
                "Question, Working, Dark theme waits for a color, Web shop, 5 open pull requests",
                "Harbor Coordinator"))
        XCTAssertTrue(says("Closed after", "Harbor Coordinator"))
        XCTAssertLessThan(
            thread("Harbor Coordinator").frame.minY, thread("Cedar Coordinator").frame.minY,
            "What waits for longest isn't first")

        // Apple Vision Pro shows a tab's badge, but doesn't say what's in it.
        #if os(iOS)
            XCTAssertTrue(
                until { (tabButton("Coordinators").value as? String)?.hasPrefix("4") == true },
                "The tab doesn't count the unread ones")
        #endif

        // Its threads fold out below it.
        app.buttons["Show 6 child threads"].firstMatch.tap()
        expect(thread("New cart page"), "The coordinator's threads don't show")
        app.buttons["Hide 6 child threads"].firstMatch.tap()
        XCTAssertTrue(thread("New cart page").goes(), "The coordinator's threads stay")

        app.buttons["order"].firstMatch.tap()
        chooseMenuItem("By name")
        expect(thread("Alder Coordinator"), "They aren't sorted by name", within: 5)
        app.buttons["order"].firstMatch.tap()
        chooseMenuItem("Hardest first")
        XCTAssertTrue(thread("Alder Coordinator").goes(), "The calm ones aren't at the end")

        _ = listed("Moss Coordinator")
        XCTAssertTrue(says("Unread", "Moss Coordinator"), "One with news doesn't say so")
        _ = listed("Harbor Coordinator")

        app.buttons["1 open question"].firstMatch.tap()
        expect(app.navigationBars["Inbox"].firstMatch, "The questions don't lead to the Inbox")
    }

    func testActsOnSeveralThreads() throws {
        try begin(at: "Active", inACrowd: true)
        choose("Select", for: "Fix the login redirect")
        expect(app.staticTexts["1 selected"].firstMatch, "It isn't selected", within: 5)
        pick("New cart page")
        expect(app.staticTexts["2 selected"].firstMatch, "A tap doesn't select", within: 5)
        app.buttons["Reply"].firstMatch.tap()
        let message = app.textFields["Message"].firstMatch
        expect(message, "There's nowhere to write", within: 5)
        message.tap()
        message.typeText("Thank you")
        app.buttons["Send"].firstMatch.tap()
        struct Sent: Decodable { let text: String }
        XCTAssertTrue(
            try until {
                let sent = try JSONDecoder().decode([Sent].self, from: ask("sent"))
                return sent.map(\.text) == ["Thank you", "Thank you"]
            }, "The two threads didn't get the message")

        // The list moves up as the bar above it goes.
        listed("Fix the login redirect").rest()
        choose("Select", for: "Fix the login redirect")
        expect(app.staticTexts["1 selected"].firstMatch, "It isn't selected again", within: 5)
        pick("New cart page")
        expect(app.staticTexts["2 selected"].firstMatch, "A tap doesn't select again", within: 5)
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
