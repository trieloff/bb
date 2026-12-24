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
            try launchConnected(with: ["-pretendFold", "\(middle)"])
            let title = "Billing Coordinator"
            _ = listed(title)
            let rows = threads.cells.staticTexts.matching(identifier: title)
            let isOnlyOne = NSPredicate(format: "count == 1")
            wait(for: [expectation(for: isOnlyOne, evaluatedWith: rows)], timeout: 10)
            XCTAssertGreaterThan(rows.firstMatch.frame.minY, middle, "The threads are up there")
            for name in ["Hide Sidebar", "Show Sidebar"] {
                XCTAssertFalse(app.buttons[name].exists, "There's a button for a second list")
            }

            app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.25)).press(
                forDuration: 0.05,
                thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.25)))
            wait(for: [expectation(for: isOnlyOne, evaluatedWith: rows)], timeout: 10)

            let thread = "Add a dark mode toggle"
            listed(thread).tap()
            expect(app.navigationBars[thread], "The thread didn't open")
            expect(messageBox, "The thread has no message box")
            XCTAssertLessThan(messageBox.frame.maxY, middle, "The box isn't on the upright half")
            XCTAssertTrue(hasThreadsInView)
            startWriting()
            XCTAssertLessThan(messageBox.frame.maxY, middle, "The keyboard moves the box")
            XCTAssertFalse(hasThreadsInView, "The threads show behind the keyboard")
        }
    }
#endif
