import XCTest

/// The tabs Active and Coordinators, with as many threads as someone has who
/// uses bb all day.
extension SmokeTests {
    private func pick(_ title: String) { listed(title).tap() }

    func testListsWhatIsPinnedUnreadAndAtWork() throws {
        try begin(at: "Work", inACrowd: true)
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

    /// What goes on in a thread is a number in its row, and its header has those that
    /// aren't above the message box.
    func testCountsWhatGoesOnInAThread() throws {
        try begin(at: "Work", inACrowd: true)
        _ = listed("Release 3.2")
        let numbers = ["1 open decision", "1 working thread", "1 queued message", "1 job"]
        for number in numbers {
            XCTAssertTrue(says(number, "Release 3.2"), "The row doesn't say \(number)")
        }
        thread("Release 3.2").tap()
        expectThread("Release 3.2", "It doesn't open")
        openHeader()
        expect(app.staticTexts["thread-facts"].firstMatch, "The header says nothing of it", within: 5)
    }

    /// Whatever there's to say of a thread, its row is as tall as the others.
    func testGivesEachRowTheSameRoom() throws {
        try begin(at: "Work", inACrowd: true)
        _ = listed("Weekly numbers")
        let rows = ["Weekly numbers", "Release 3.2", "Ideas for the shop", "Fix the login redirect"]
        XCTAssertTrue(says("Orders are up", "Weekly numbers"))
        let heights = rows.map { ((thread($0).place?.height ?? 0) * 2).rounded() / 2 }
        XCTAssertGreaterThan(heights[0], 0)
        XCTAssertEqual(Set(heights).count, 1, "The rows differ: \(heights)")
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

    /// The system leaves its title out above a field. An open iPhone Duo has a list as an
    /// iPad does.
    func testNamesTheSearch() throws {
        #if os(iOS)
            try begin()
            showList()
            let title = app.staticTexts["list-title"].firstMatch
            guard UIDevice.current.userInterfaceIdiom == .pad || title.comes(within: 3) else {
                let own = app.navigationBars["Search"].firstMatch
                return XCTAssertTrue(own.exists, "Nothing says what the list is")
            }
            expect(title, "Nothing says what the list is", within: 5)
            XCTAssertTrue(title.isHittable, "It's covered")
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.lifetime = .keepAlways
            add(picture)
            XCTAssertEqual(title.label, "Search")
            XCTAssertFalse(
                title.frame.intersects(app.buttons["settings"].firstMatch.frame), "It's under the buttons")
        #endif
    }

    private var openThisWeek: XCUIElement {
        app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "\\d+ open, .* a week ago")
        ).firstMatch
    }

    /// The band becomes a strip, which fills up on the way down and is gone at the top.
    func testFillsTheStripOnTheWayDown() throws {
        try begin(at: "Projects", inACrowd: true)
        expect(openThisWeek, "It isn't said how much is open")
        let all = openThisWeek.label.prefix { $0 != " " }
        let strip = app.descendants(matching: .any)["water-strip"].firstMatch
        XCTAssertFalse(strip.exists)
        threads.firstMatch.swipeUp()
        expect(strip, "No strip stays", within: 5)
        XCTAssertEqual(strip.frame.width, threads.firstMatch.frame.width, accuracy: 1)
        let first = strip.label
        threads.firstMatch.swipeUp()
        XCTAssertTrue(until { strip.label != first }, "It doesn't fill up: \(first)")
        _ = until(within: 40) {
            threads.firstMatch.swipeUp(velocity: .fast)
            return strip.label.hasPrefix("\(all) of \(all)")
        }
        XCTAssertEqual(strip.label, "\(all) of \(all) open, down to here")
        _ = until(within: 20) {
            threads.firstMatch.swipeDown(velocity: .fast)
            return !strip.exists
        }
        XCTAssertFalse(strip.exists, "The strip stays at the top")
    }

    /// A server with an older plugin says nothing of the week.
    func testListsCoordinatorsWithoutWater() throws {
        try begin(at: "Projects", inACrowd: true, isDry: true)
        expect(app.staticTexts["45 coordinators, 9 at work"].firstMatch, "They aren't counted")
        threads.firstMatch.swipeUp()
        XCTAssertFalse(app.descendants(matching: .any)["water-strip"].firstMatch.exists)
    }

    func testListsCoordinatorsWithTheirProjects() throws {
        try begin(at: "Projects", inACrowd: true)
        expect(openThisWeek, "It isn't said how much is open")
        XCTAssertTrue(
            says(
                "Question, Working, Dark theme waits for a color, Web shop, 5 open pull requests",
                "Harbor Coordinator"))
        XCTAssertTrue(says("open, most for", "Harbor Coordinator"))
        XCTAssertLessThan(
            thread("Harbor Coordinator").frame.minY, thread("Cedar Coordinator").frame.minY,
            "What waits for longest isn't first")

        // Apple Vision Pro shows a tab's badge, but doesn't say what's in it.
        #if os(iOS)
            XCTAssertTrue(
                until { (tabButton("Projects").value as? String)?.hasPrefix("4") == true },
                "The tab doesn't count the unread ones")
        #endif

        // Its threads fold out below it.
        app.buttons["Show 6 child threads"].firstMatch.tap()
        expect(thread("New cart page"), "The coordinator's threads don't show")
        app.buttons["Hide 6 child threads"].firstMatch.tap()
        XCTAssertTrue(thread("New cart page").goes(), "The coordinator's threads stay")

        app.buttons["order"].firstMatch.tap()
        chooseMenuItem("Name")
        expect(thread("Alder Coordinator"), "They aren't sorted by name", within: 5)
        app.buttons["order"].firstMatch.tap()
        chooseMenuItem("Hardest")
        XCTAssertTrue(thread("Alder Coordinator").goes(), "The calm ones aren't at the end")

        _ = listed("Moss Coordinator")
        XCTAssertTrue(says("Unread", "Moss Coordinator"), "One with news doesn't say so")
        _ = listed("Harbor Coordinator")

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

    private func card(_ name: String) -> XCUIElement {
        threads.buttons.matching(identifier: "pinned")["\(name) Coordinator"].firstMatch
    }

    func testPinsCoordinatorsAsCards() throws {
        // On an iPad the offer to pin it again has the place of the thread's title.
        try begin(at: "Projects", undoTime: 2, inACrowd: true)
        expect(openThisWeek, "It isn't said how much is open")
        choose("Pin", for: "Harbor Coordinator")
        expect(card("Harbor"), "It isn't a card", within: 5)
        XCTAssertTrue(thread("Harbor Coordinator").goes(), "It's in the list as well")
        XCTAssertTrue(
            until {
                (card("Harbor").value as? String)?.hasPrefix(
                    "Question, Working, Dark theme waits for a color, Web shop") == true
            }, "The card doesn't say what the row did")
        choose("Pin", for: "Cedar Coordinator")
        // Where little fits, its row was below the first screen.
        showTopOfList()
        XCTAssertTrue(until { cards == ["Cedar", "Harbor"] }, "\(cards)")

        card("Harbor").rest()
        card("Harbor").press(forDuration: 0.8)
        expect(menuItem("Unpin"), "The card has no menu", within: 5)
        chooseMenuItem("Unpin")
        XCTAssertTrue(card("Harbor").goes(), "It stays a card")
        _ = listed("Harbor Coordinator")
        card("Cedar").tap()
        expectThread("Cedar Coordinator", "Its card doesn't open it")
    }

    func testPutsTheCardsInOrder() throws {
        let names = coordinators(["Harbor", "Cedar", "Moss", "Quill", "Birch"])
        try begin(at: "Projects", inACrowd: true, pinning: names)
        expect(card("Harbor"), "There are no cards")
        XCTAssertEqual(cards, ["Harbor", "Cedar", "Moss", "Quill", "Birch"])
        XCTAssertEqual(card("Harbor").frame.width, card("Quill").frame.width, accuracy: 1)
        XCTAssertGreaterThan(card("Birch").frame.width, card("Quill").frame.width * 2)

        if Self.canDrag {
            drag(card("Harbor"), to: card("Quill"))
        } else {
            for _ in 1...3 {
                card("Harbor").press(forDuration: 0.8)
                chooseMenuItem("Move right")
            }
        }
        XCTAssertTrue(
            until { cards == ["Cedar", "Moss", "Quill", "Harbor", "Birch"] }, "\(cards)")
        XCTAssertTrue(
            try until {
                let heard = try heard()
                return heard.contains(#""after":"thr_coord_quill""#)
                    && heard.contains(#""before":"thr_coord_birch""#)
            }, "The server didn't hear of it")

        // The same without dragging.
        card("Moss").press(forDuration: 0.8)
        chooseMenuItem("Move left")
        XCTAssertTrue(
            until { cards == ["Moss", "Cedar", "Quill", "Harbor", "Birch"] }, "\(cards)")

        _ = try ask("refuse-pins", Data())
        card("Moss").press(forDuration: 0.8)
        chooseMenuItem("Move right")
        let alert = app.alerts["That didn't work"].firstMatch
        expect(alert, "It doesn't say that it was refused", within: 5)
        alert.buttons["OK"].firstMatch.tap()
        XCTAssertTrue(
            until { cards == ["Moss", "Cedar", "Quill", "Harbor", "Birch"] }, "It didn't go back")
    }

    func testPinsACoordinatorDraggedUp() throws {
        try XCTSkipIf(!Self.canDrag, "A test can't drag there.")
        try begin(at: "Projects", inACrowd: true, pinning: coordinators(["Harbor", "Cedar"]))
        expect(card("Harbor"), "There are no cards")
        let row = thread("Quill Coordinator")
        expect(row, "It isn't in the list")
        drag(row, to: card("Cedar"))
        XCTAssertTrue(until { cards == ["Harbor", "Quill", "Cedar"] }, "\(cards)")
        XCTAssertTrue(thread("Quill Coordinator").goes(), "It's in the list as well")
    }

    func testKeepsWhatIsDragged() throws {
        try XCTSkipIf(!Self.canDrag, "A test can't drag there.")
        try dragAbout([])
    }

    /// The system tells it late, or not at all, that something was let go.
    func testKeepsWhatIsDraggedInABusyApp() throws {
        try XCTSkipIf(!Self.canDrag, "A test can't drag there.")
        try dragAbout(["busy"])
    }

    private func dragAbout(_ looks: [String]) throws {
        try begin(at: "Projects", inACrowd: true, pinning: coordinators(["Harbor", "Cedar"]), looking: looks)
        expect(card("Harbor"), "There are no cards")
        func drag(_ element: XCUIElement, onto other: XCUIElement) {
            self.drag(element, to: other)
            // Until it has time again.
            if !looks.isEmpty { RunLoop.current.run(until: .now + 4) }
        }
        drag(card("Harbor"), onto: thread("Quill Coordinator"))
        XCTAssertFalse(until(within: 1) { cards != ["Harbor", "Cedar"] }, "Let go elsewhere: \(cards)")
        XCTAssertFalse(try heard().contains(#""after""#), "Let go elsewhere, and the server heard of it")

        drag(thread("Quill Coordinator"), onto: card("Cedar"))
        XCTAssertTrue(until { cards == ["Harbor", "Quill", "Cedar"] }, "\(cards)")
        XCTAssertTrue(try until { try heard().contains(#""before":"thr_coord_cedar""#) }, "It isn't saved")

        drag(card("Harbor"), onto: card("Quill"))
        XCTAssertTrue(until { cards == ["Quill", "Harbor", "Cedar"] }, "\(cards)")
        XCTAssertTrue(try until { try heard().contains(#""after":"thr_coord_quill""#) }, "It isn't saved")
    }

    /// Something is new every few seconds, also while a finger is on a card.
    func testHoldsAndDragsACardWhileThereIsNews() throws {
        try begin(at: "Projects", inACrowd: true, pinning: coordinators(["Harbor", "Cedar"]))
        expect(card("Harbor"), "There are no cards")
        try ask("read/thr_coord_harbor", after: 0.4)
        card("Harbor").press(forDuration: 1)
        expect(menuItem("Unpin"), "No menu opens", within: 5)
        try ask("read/thr_coord_quill", after: 0)
        try ask("read/thr_coord_cedar", after: 0.5)
        XCTAssertFalse(menuItem("Unpin").goes(within: 2), "What's new closes the menu")
        chooseMenuItem("Move right")
        XCTAssertTrue(until { cards == ["Cedar", "Harbor"] }, "\(cards)")

        guard Self.canDrag else { return }
        for delay in [0.3, 1, 1.4] { try ask("read/thr_coord_fern", after: delay) }
        drag(card("Harbor"), to: card("Cedar"))
        XCTAssertTrue(until { cards == ["Harbor", "Cedar"] }, "\(cards)")
    }

    /// Asks the stand-in server while the test goes on.
    func ask(_ place: String, after delay: Double) throws {
        let url = try XCTUnwrap(URL(string: try address("BB_SERVER") + "/stand-in/" + place))
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            URLSession.shared.dataTask(with: request).resume()
        }
    }

    /// Not with the hands of Apple Vision Pro. `PinOrderTests` has what a drop does.
    private static var canDrag: Bool {
        #if os(visionOS)
            false
        #else
            true
        #endif
    }

    private func drag(_ element: XCUIElement, to other: XCUIElement) {
        element.press(
            forDuration: 0.6, thenDragTo: other, withVelocity: .slow, thenHoldForDuration: 0.6)
    }

    private func keepGrid(_ name: String) throws {
        // What changes may still fade.
        RunLoop.current.run(until: .now + 1)
        guard let folder = ProcessInfo.processInfo.environment["BB_PICTURES"] else { return }
        try XCUIScreen.main.screenshot().pngRepresentation.write(
            to: URL(filePath: folder).appending(path: "grid \(name).png"))
    }

    /// For a person to look at, too.
    func testShowsTheCards() throws {
        // Their colours are far from each other, as bb-decisions gives them.
        let five = ["Harbor", "Lantern", "Birch", "Hazel", "Poppy"]
        let isForLooks = ProcessInfo.processInfo.environment["BB_PICTURES"] != nil
        for names in [["Birch", "Harbor"], five] {
            for looks in isForLooks ? [[], ["dark"], ["large"], ["contrast"]] : [[]] {
                try begin(
                    at: "Projects", inACrowd: true,
                    pinning: coordinators(names), looking: looks)
                expect(card(names[0]), "There are no cards")
                if looks != ["large"] { XCTAssertEqual(cards, names) }
                try keepGrid("\(names.count) \(looks.first ?? "light")")
            }
        }
        #if os(iOS)
            // Beside the list, the card of the thread that's open says so.
            guard UIDevice.current.userInterfaceIdiom == .pad else { return }
            XCUIDevice.shared.orientation = .landscapeLeft
            defer { XCUIDevice.shared.orientation = .portrait }
            for looks in isForLooks ? [[], ["dark"]] : [[]] {
                try begin(at: "Projects", inACrowd: true, pinning: coordinators(five), looking: looks)
                expect(card(five[1]), "There are no cards")
                card(five[1]).tap()
                expectThread("\(five[1]) Coordinator", "Its card doesn't open it")
                expect(card(five[1]), "The list isn't beside it")
                XCTAssertTrue(until { card(five[1]).isSelected }, "It isn't marked as open")
                XCTAssertFalse(card(five[0]).isSelected, "Another one is marked as well")
                try keepGrid("open \(looks.first ?? "light")")
            }
        #endif
    }

    func testRepliesAgainOnlyToThoseThatDidNotGetIt() throws {
        try begin(
            at: "Work", inACrowd: true,
            failing: [Failure(path: "/threads/thr_new_cart_page/send", status: 400, times: 1)])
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

        let alert = app.alerts["That didn't work"].firstMatch
        expect(alert, "Nothing says that one didn't get it", within: 10)
        alert.buttons.firstMatch.tap()
        expect(app.staticTexts["1 selected"].firstMatch, "That one isn't selected", within: 5)
        app.buttons["Reply"].firstMatch.tap()
        expect(message, "There's nowhere to write", within: 5)
        XCTAssertTrue(until { message.value as? String == "Thank you" }, "The words are gone")
        app.buttons["Send"].firstMatch.tap()
        struct Sent: Decodable { let thread: String }
        XCTAssertTrue(
            try until {
                let sent = try JSONDecoder().decode([Sent].self, from: ask("sent"))
                return sent.map(\.thread) == ["thr_fix_the_login_redirect", "thr_new_cart_page"]
            }, "They didn't get it once each")
    }

    func testActsOnSeveralThreads() throws {
        try begin(at: "Work", inACrowd: true)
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

extension XCUIElement {
    /// A coordinator's name on its card, and where that is.
    fileprivate var placedName: (name: String, place: CGRect)? {
        guard let card = try? snapshot() else { return nil }
        return (card.label.replacing(" Coordinator", with: ""), card.frame)
    }
}
