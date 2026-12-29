#if os(iOS)
    import XCTest

    /// The palette, and going back and forward, on an iPad with a keyboard.
    extension SmokeTests {
        private var field: XCUIElement { app.textFields["palette-field"].firstMatch }
        private var back: XCUIElement { app.buttons["go-back"].firstMatch }
        private var forward: XCUIElement { app.buttons["go-forward"].firstMatch }

        private func skipsPhones() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "A phone has the search instead.")
        }

        private func openPalette(file: StaticString = #filePath, line: UInt = #line) {
            app.typeKey("k", modifierFlags: .command)
            XCTAssertTrue(field.comes(), "⌘K doesn't open the palette", file: file, line: line)
        }

        private func expectInFront(
            _ thread: DemoThread, _ message: String, file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertTrue(
                until(within: 10) { messageBox.exists && messageBox.label.contains(thread.title) },
                "\(message): \(messageBox.exists ? messageBox.label : "no box")", file: file, line: line)
        }

        private func visit(_ threads: DemoThread...) {
            for thread in threads {
                listed(thread.title).tap()
                expectInFront(thread, "It doesn't open")
            }
        }

        func testSwitchesToTheOtherThreadAndBack() throws {
            try skipsPhones()
            layDown()
            try begin()
            visit(.toggle, .checkout)
            for thread in [DemoThread.toggle, .checkout] {
                openPalette()
                field.typeText("\n")
                expectInFront(thread, "Return doesn't lead to the thread before")
                XCTAssertTrue(field.goes(), "It stays open")
            }
        }

        func testFindsAThreadInSpiteOfAMistake() throws {
            try skipsPhones()
            layDown()
            try begin(in: .toggle)
            expect(messageBox, "The thread didn't open")
            openPalette()
            field.typeText("flkay\n")
            expectInFront(.checkout, "It isn't found")
        }

        func testDoesACommandFromThePalette() throws {
            try skipsPhones()
            layDown()
            try begin(in: .toggle)
            expect(app.buttons["Hide Sidebar"].firstMatch, "The list isn't there")
            openPalette()
            field.typeText("sidebar\n")
            expect(app.buttons["Show Sidebar"].firstMatch, "The list stays", within: 5)
        }

        func testHidesTheListWithTheKeyboard() throws {
            try skipsPhones()
            try XCTSkipIf(hasQuit, "The first keys don't get to an app begun again.")
            layDown()
            try begin(in: .toggle)
            for title in ["Hide Sidebar", "Show Sidebar"] {
                let button = app.buttons[title].firstMatch
                expect(button, "“\(title)” isn't there", within: 5)
                // Until then it's a key that's held.
                sleep(1)
                app.typeKey("s", modifierFlags: [.command, .control])
                XCTAssertTrue(button.goes(), "⌃⌘S doesn't do “\(title)”")
            }
        }

        func testGivesTheCursorBackToTheMessage() throws {
            try skipsPhones()
            layDown()
            try begin(in: .toggle)
            startWriting()
            messageBox.typeText("Hello")
            // Above the keyboard, which may show with the bar on it.
            let beside = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.3))
            for close in [{ beside.tap() }, { self.app.typeKey("k", modifierFlags: .command) }] {
                openPalette()
                field.typeText("dark")
                close()
                XCTAssertTrue(field.goes(), "It stays open")
                app.typeText("!")
            }
            XCTAssertTrue(until { message == "Hello!!" }, message)
        }

        func testSearchesForWhatThePaletteDoesNotHave() throws {
            try skipsPhones()
            layDown()
            try begin(in: .toggle)
            expect(messageBox, "The thread didn't open")
            openPalette()
            field.typeText("zebra\n")
            let search = app.searchFields.firstMatch
            expect(search, "It doesn't lead to the search", within: 5)
            XCTAssertTrue(until { search.value as? String == "zebra" }, "\(search.value ?? "")")
        }

        func testHasAnAgentLookFromThePalette() throws {
            try skipsPhones()
            layDown()
            try begin(in: .toggle)
            expect(messageBox, "The thread didn't open")
            openPalette()
            field.typeText("zebra")
            let row = app.buttons["Ask an agent to find “zebra”"].firstMatch
            expect(row, "It doesn't offer to ask an agent", within: 5)
            row.tap()
            expectInFront(.search, "The agent's thread doesn't open")
            XCTAssertTrue(try heard().contains("Find this in bb: “zebra”"), (try? heard()) ?? "")
        }

        func testGoesBackAndForwardThroughThreads() throws {
            try skipsPhones()
            layDown()
            try begin()
            expect(back, "There's no button to go back")
            // Back may lead to the Inbox, where the app begins with what waits first.
            XCTAssertFalse(forward.isEnabled, "There's a way forward already")
            let places = [back.frame, forward.frame]
            visit(.toggle, .checkout, .search)
            XCTAssertTrue(until { back.isEnabled } && !forward.isEnabled)

            back.tap()
            expectInFront(.checkout, "The button doesn't go back")
            app.typeKey("[", modifierFlags: .command)
            expectInFront(.toggle, "⌘[ doesn't go back")
            XCTAssertTrue(until { forward.isEnabled }, "There's no way forward")
            app.typeKey("]", modifierFlags: .command)
            expectInFront(.checkout, "⌘] doesn't go forward")
            XCTAssertEqual([back.frame, forward.frame], places, "They move")

            forward.press(forDuration: 0.8)
            expect(menuItem(DemoThread.search.title), "Holding it doesn't list where it leads", within: 5)
            chooseMenuItem(DemoThread.search.title)
            expectInFront(.search, "Its list doesn't lead there")
        }
    }
#endif
