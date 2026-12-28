#if os(iOS)
    import XCTest

    extension SmokeTests {
        private var hasThreadsInView: Bool {
            threads.cells.allElementsBoundByIndex.contains(where: \.isHittable)
        }

        /// An iPhone Duo standing like a laptop, on an iPad, whose window is as
        /// wide: a simulated one can't be folded from here.
        func testHasTheThreadsOnTheFlatHalfOnly() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "The fold is only pretended on iPads.")
            let middle = 600.0
            try begin(fold: middle)
            let title = "Billing Coordinator"
            _ = listed(title)
            let rows = threads.cells.staticTexts.matching(identifier: title)
            XCTAssertTrue(until(within: 10) { rows.count == 1 }, "There are \(rows.count) lists")
            XCTAssertGreaterThan(rows.firstMatch.frame.minY, middle, "The threads are up there")
            for name in ["Hide Sidebar", "Show Sidebar"] {
                XCTAssertFalse(app.buttons[name].exists, "There's a button for a second list")
            }

            app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.25)).press(
                forDuration: 0.05,
                thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.25)))
            XCTAssertTrue(until(within: 10) { rows.count == 1 }, "There are \(rows.count) lists")

            let thread = "Add a dark mode toggle"
            listed(thread).tap()
            expect(app.navigationBars[thread].firstMatch, "The thread didn't open")
            expect(messageBox, "The thread has no message box")
            XCTAssertLessThan(messageBox.frame.maxY, middle, "The box isn't on the upright half")
            XCTAssertTrue(hasThreadsInView)
            startWriting()
            XCTAssertLessThan(messageBox.frame.maxY, middle, "The keyboard moves the box")
            XCTAssertFalse(hasThreadsInView, "The threads show behind the keyboard")
        }

        /// An iPhone Duo that's all the way open, on an iPad that would fold somewhere
        /// out of sight.
        func testKeepsTheMessageBoxInViewBesideTheList() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "The fold is only pretended on iPads.")
            layDown()
            try begin(in: .toggle, fold: 5000)
            let hide = app.buttons["Hide Sidebar"].firstMatch
            expect(hide, "The list isn't beside the thread")
            startWriting()
            checkKeyboardIsBelowTheBox()
            hide.tap()
            expect(app.buttons["Show Sidebar"].firstMatch, "The list stays")
            if !app.keyboards.firstMatch.exists { startWriting() }
            checkKeyboardIsBelowTheBox()
        }

        /// The page has the messages of a thread the app can't load, and ends above the
        /// box.
        func testHidesTheListBesideAThreadOnlyThePageHas() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "The fold is only pretended on iPads.")
            layDown()
            try begin(fold: 5000, failing: [Failure(path: "/threads/thr_coordinator_0($|/)", status: 400)])
            listed("Webshop Coordinator").tap()
            expect(messageBox, "The thread has no message box")
            messageBox.rest()
            for name in ["Hide Sidebar", "Show Sidebar", "Hide Sidebar"] {
                let list = app.buttons[name].firstMatch
                expect(list, "There's no button for the list")
                list.tap()
                messageBox.rest()
                let place = messageBox.frame
                XCTAssertFalse(
                    until(within: 1) { messageBox.frame != place }, "The box doesn't come to rest")
            }
        }

        private func checkKeyboardIsBelowTheBox() {
            messageBox.rest()
            let keyboard = app.keyboards.firstMatch.frame
            XCTAssertLessThan(messageBox.frame.maxY, keyboard.minY, "The keyboard covers the box")
            XCTAssertLessThan(
                conversation.frame.minY, messageBox.frame.minY - 100, "The messages have no room")
        }

        /// As above. With a bar beside its camera, a column for the details would take
        /// that from the thread, and with it the button that closes them.
        func testHasTheDetailsOverTheThreadBesideTheList() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "The fold is only pretended on iPads.")
            layDown()
            try begin(in: .toggle, fold: 5000)
            expect(messageBox, "The thread has no message box")
            for name in ["Hide Sidebar", "Show Sidebar"] {
                messageBox.rest()
                let place = messageBox.frame
                XCTAssertFalse(details.exists, "The details show unasked")
                app.buttons["details"].firstMatch.tap()
                expect(details, "The details don't open")
                XCTAssertEqual(messageBox.place, place, "The details move the thread")
                app.buttons["Close"].firstMatch.tap()
                XCTAssertTrue(details.goes(), "The details stay")
                let list = app.buttons[name].firstMatch
                expect(list, "There's no button for the list")
                list.tap()
            }
        }
    }
#endif
