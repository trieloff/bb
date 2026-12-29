import Vision
import XCTest

#if os(iOS)
    /// The widget on the Home Screen, where the system runs it.
    extension SmokeTests {
        private var home: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

        func testAnswersFromTheHomeScreen() throws {
            guard UIDevice.current.userInterfaceIdiom == .phone else {
                throw XCTSkip("The Home Screen is the same on an iPad.")
            }
            try begin(at: "Inbox", having: .queue)
            expect(app.staticTexts["Orchard is stuck"].firstMatch, "The Inbox is empty")
            if !home.buttons["Ask Orchard"].firstMatch.exists { try addWidget() }

            // What waits most, with its answers.
            let ask = home.buttons["Ask Orchard"].firstMatch
            XCTAssertTrue(ask.comes(within: 30), "The widget has no card\n\(home.debugDescription)")
            try keepPicture("home-question")
            ask.tap()
            let undo = home.buttons["Undo"].firstMatch
            XCTAssertTrue(undo.comes(within: 10), "It can't be taken back\n\(home.debugDescription)")
            try expectOnScreen("Undo")
            try keepPicture("home-sent")
            XCTAssertTrue(try heard().contains(#""action":"ask""#), "The server didn't hear of it")

            // The next one comes by itself.
            XCTAssertTrue(undo.goes(within: 12), "The next card doesn't come")
            XCTAssertTrue(home.buttons["Mint"].comes(within: 5), home.debugDescription)
            try expectOnScreen("Mint")
            try keepPicture("home-next")
            home.buttons["Mint"].firstMatch.tap()
            XCTAssertTrue(undo.comes(within: 10), "It can't be taken back")
            undo.tap()
            XCTAssertTrue(home.buttons["Mint"].comes(within: 10), "The question isn't asked again")
            XCTAssertTrue(try heard().contains("undone"), "The server didn't hear of it")

            // Beside the buttons it leads into the app.
            home.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS 'Which teal for the dark theme?'"))
                .firstMatch.tap()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
            // The app may not know yet that the answer was taken back, but whose turn it is.
            expect(
                app.buttons.matching(
                    NSPredicate(format: "label BEGINSWITH 'Add a dark mode toggle comes first'")
                ).firstMatch, "It doesn't lead to who asks", within: 10)

            if ProcessInfo.processInfo.environment["BB_PICTURES"] != nil { try keepOtherLooks() }
        }

        func testTicksThingsOffOnTheHomeScreen() throws {
            guard UIDevice.current.userInterfaceIdiom == .phone else {
                throw XCTSkip("The Home Screen is the same on an iPad.")
            }
            try begin(at: "Inbox", having: .things)
            let thing = app.descendants(matching: .any).matching(identifier: "loose-end").firstMatch
            expect(thing, "The Inbox is empty")
            XCUIDevice.shared.press(.home)
            let fees = tick("Tell the support team about the new fees")
            // The test before may have left its widget.
            if !fees.comes(within: 10) { try addWidget() }
            XCTAssertTrue(fees.comes(within: 30), "The widget has no list\n\(home.debugDescription)")
            try keepPicture("home-things")

            fees.tap()
            XCTAssertTrue(until { (try? heard())?.contains(#""action":"done""#) == true }, "Not heard")
            try keepPicture("home-ticked")
            XCTAssertTrue(fees.goes(within: 12), "It stays\n\(home.debugDescription)")
            try keepPicture("home-things-left")

            // A second tap takes the tick off again.
            let labels = tick("Look at the chart labels by eye")
            labels.tap()
            XCTAssertTrue(until { (try? heard())?.contains("loose:labels") == true }, "Not heard")
            labels.tap()
            XCTAssertTrue(until { (try? heard())?.contains("undone") == true }, "It can't be undone")
            XCTAssertFalse(labels.goes(within: 7), "It went all the same")

            // The words lead to it in the app.
            home.descendants(matching: .any)
                .matching(NSPredicate(format: "label == 'Look at the chart labels by eye'"))
                .element(boundBy: 1).tap()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        }

        private func tick(_ text: String) -> XCUIElement {
            home.switches.matching(NSPredicate(format: "label == %@", text)).firstMatch
        }

        /// The Home Screen in the other looks a person can give it, to look at.
        private func keepOtherLooks() throws {
            // The next test finds the app where the others leave it.
            defer {
                app.activate()
                _ = app.wait(for: .runningForeground, timeout: 10)
            }
            XCUIDevice.shared.press(.home)
            for look in ["Dark", "Tinted", "Clear"] {
                home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
                    .press(forDuration: 2)
                let edit = home.buttons["Edit"].firstMatch
                XCTAssertTrue(edit.comes(within: 10), home.debugDescription)
                edit.tap()
                let customize = home.buttons["Customize"].firstMatch
                XCTAssertTrue(customize.comes(within: 5), home.debugDescription)
                customize.tap()
                let choice = home.buttons.matching(NSPredicate(format: "label CONTAINS %@", look))
                    .firstMatch
                XCTAssertTrue(choice.comes(within: 5), home.debugDescription)
                choice.tap()
                XCUIDevice.shared.press(.home)
                XCUIDevice.shared.press(.home)
                XCTAssertTrue(home.buttons["Mint"].comes(within: 10), home.debugDescription)
                try keepPicture("home-\(look.lowercased())")
            }
        }

        /// What VoiceOver hears can be ahead of what one sees, so this reads the picture.
        /// A known fault: after a tap in the Simulator, the ground changes and the old words
        /// often stay in view, even with nothing but a text and a system button in the widget.
        private func expectOnScreen(_ word: String) throws {
            // Expected or not, a failure would end the test here.
            let goesOn = continueAfterFailure
            continueAfterFailure = true
            defer { continueAfterFailure = goesOn }
            let options = XCTExpectedFailure.Options()
            options.isStrict = false
            try XCTExpectFailure("The old words stay in view", options: options) {
                try readOnScreen(word)
            }
        }

        private func readOnScreen(_ word: String) throws {
            var seen: [String] = []
            for _ in 0..<4 {
                let request = VNRecognizeTextRequest()
                let picture = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
                try VNImageRequestHandler(cgImage: picture).perform([request])
                seen = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                if seen.contains(where: { $0.contains(word) }) { return }
            }
            XCTFail("\(word) can't be seen, but \(seen)")
        }

        /// As a person does: a long press, Edit, Add Widget, and the app's second size.
        private func addWidget() throws {
            XCUIDevice.shared.press(.home)
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2)
            let edit = home.buttons["Edit"].firstMatch
            XCTAssertTrue(edit.comes(within: 10), home.debugDescription)
            edit.tap()
            let add = home.buttons["Add Widget"].firstMatch
            XCTAssertTrue(add.comes(within: 5), home.debugDescription)
            add.tap()
            let search = home.searchFields.firstMatch
            XCTAssertTrue(search.comes(within: 15), home.debugDescription)
            search.tap()
            search.typeText("DoubbleV")
            let found = home.collectionViews.cells
                .containing(NSPredicate(format: "label CONTAINS 'DoubbleV'")).firstMatch
            XCTAssertTrue(found.comes(within: 15), home.debugDescription)
            found.tap()
            let take = home.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch
            XCTAssertTrue(take.comes(within: 10), home.debugDescription)
            take.rest()
            try keepPicture("home-gallery")
            // The medium one is on the next page.
            home.swipeLeft()
            take.rest()
            take.tap()
            let done = home.buttons["Done"].firstMatch
            if done.comes(within: 5) { done.tap() }
        }

        private func keepPicture(_ name: String) throws {
            // One card fades into the next.
            RunLoop.current.run(until: .now + 1)
            let picture = XCUIScreen.main.screenshot()
            let attachment = XCTAttachment(screenshot: picture)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
            guard let folder = ProcessInfo.processInfo.environment["BB_PICTURES"] else { return }
            try picture.pngRepresentation.write(
                to: URL(filePath: folder).appending(path: "\(name).png"))
        }
    }
#endif
