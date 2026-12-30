import XCTest

/// Goes through what waits in the Inbox, one card after the other, with the
/// samples of stand-in-queue.mjs.
extension SmokeTests {
    /// What the answers are in: the page with the card, or beside a list what
    /// unfolds in the message box of the thread.
    private var page: XCUIElement { hasPanel ? any("panel") : app.scrollViews["inbox"].firstMatch }
    private var card: XCUIElement { any(hasPanel ? "panel-title" : "card") }
    private func any(_ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }
    private func isTicked(_ element: XCUIElement) -> Bool { element.value as? String == "1" }
    /// A button, or a switch where several may be chosen.
    private func answer(_ id: String) -> XCUIElement { any("answer-\(id)") }

    private func expectCard(_ text: String, _ message: String) {
        let isThere = until(within: 8) { card.exists && card.label.contains(text) }
        XCTAssertTrue(isThere, "\(message)\n\(app.debugDescription)")
    }

    /// The card or its answers scroll where there's little room.
    private func press(_ button: XCUIElement, _ message: String) {
        let view = page.exists ? page : app.windows.firstMatch
        if !button.isHittable { reach(button, in: view) }
        expect(button, message, within: 5)
        // A menu that still opens lets a tap go past.
        button.rest()
        button.tap()
    }

    /// Takes someone's card from the pile, over the card or at its side.
    private func go(to name: String) {
        let inPile = any("pile-\(name)")
        // While one writes, the keyboard may leave the pile no room.
        #if os(iOS)
            if UIDevice.current.userInterfaceIdiom == .pad {
                showList()
            } else if app.keyboards.firstMatch.exists {
                let top = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                top.press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(
                    withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
            }
        #endif
        expect(inPile, "\(name) isn't in the pile", within: 5)
        // It's in there with whose card comes first, if somebody asked for one.
        let strip = app.descendants(matching: .any)["What waits"].firstMatch
        for _ in 0..<12 {
            // Asking whether one out of sight can be tapped would fail the test.
            let (middle, width) = (inPile.frame.midX, strip.exists ? strip.frame.width : 0)
            // An iPhone Duo has its buttons over the last fifth.
            if width == 0 || middle > 60 && middle < width * 0.7 { break }
            // Only as far as it takes, and slowly, or it goes past and back again.
            let way = max(-0.3, min(0.3, (middle / width - 0.4) / 2))
            strip.coordinate(withNormalizedOffset: CGVector(dx: 0.4 + way, dy: 0.7)).press(
                forDuration: 0.05,
                thenDragTo: strip.coordinate(withNormalizedOffset: CGVector(dx: 0.4 - way, dy: 0.7)),
                withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        inPile.tap()
    }

    /// Also while something waits: below the card, or in the list beside a thread.
    private func expectWhatComes() throws {
        #if os(iOS)
            if hasPanel { showList() }
            XCTAssertTrue(until(within: 10) { any("up-next").exists }, "It doesn't say what comes")
            try keepPicture("up-next-below")
            if hasPanel { uncover() }
        #endif
    }

    func testAnswersCardAfterCard() throws {
        try begin(at: "Inbox", having: .queue)
        expectCard("Main fails, 4 workers have stopped", "What stands still isn't first")
        try expectWhatComes()
        if !hasPanel { XCTAssertTrue(card.value as? String == "1 of 9", "\(card.value ?? "")") }

        press(answer("ask"), "There's no way to ask")
        expectCard("Which teal", "It doesn't go on to the next one")
        XCTAssertTrue(try heard().contains(#""action":"ask""#))
        expect(app.buttons["undo-answer"].firstMatch, "It can't be taken back", within: 5)
        // The list beside it has one as well, which may be out of sight.
        let undo = try XCTUnwrap(
            app.buttons.matching(identifier: "undo-answer").allElementsBoundByIndex.first { $0.isHittable },
            "It's out of reach")
        undo.rest()
        undo.tap()
        expect(any("pile-Orchard"), "It doesn't come back", within: 5)
        if !hasPanel { XCTAssertTrue(until { card.value as? String == "2 of 9" }, "\(card.value ?? "")") }

        press(answer("Teal #14B8A6"), "There's no Teal")
        expectCard("When does release 3.2 go out?", "It doesn't go on to the questions")
        XCTAssertTrue(try heard().contains(#""values":["Teal #14B8A6"]"#))
    }

    /// Writes so much that the field grows, on a card or on the page of a question. It and its
    /// button have to stay over the keyboard.
    private func writeALot(_ picture: String) throws -> String {
        let field = any("reply")
        let send = app.buttons["send-reply"].firstMatch
        press(field, "There's nowhere to write")
        waitForKeyboardToSettle()
        let height = field.frame.height
        let words = Array(repeating: "Tell the other thread what is still missing.", count: 6)
            .joined(separator: " ")
        field.typeText(words)
        XCTAssertTrue(until { field.frame.height > height * 2 }, "It doesn't grow")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(
            until {
                let end = keyboard.exists ? keyboard.frame.minY : app.frame.maxY
                return field.frame.maxY <= end && send.isHittable && send.frame.maxY <= end
            }, "The keyboard covers it: \(field.frame), \(send.frame), \(keyboard.frame)")
        try keepPicture(picture)
        return words
    }

    func testAnswersInOnesOwnWords() throws {
        try begin(on: .harbor)
        expectCard("Which teal", "It doesn't begin there")
        let words = try writeALot("writing-below")
        // What was begun waits while one looks at another card.
        go(to: "Falcon")
        expectCard("release 3.2", "It doesn't go there")
        go(to: "Harbor")
        XCTAssertTrue(until { any("reply").value as? String == words }, "It forgot what was begun")
        press(app.buttons["send-reply"].firstMatch, "It can't be sent")
        XCTAssertTrue(try until { try heard().contains(#""text":"\#(words)""#) }, (try? heard()) ?? "")
    }

    func testAnswersSeveralQuestions() throws {
        try begin(on: .falcon)
        press(answer("Thursday"), "The first question isn't there")
        press(answer("Blog"), "It doesn't go on to the second")
        press(answer("Changelog"), "Only one can be chosen")
        press(app.buttons["next-question"].firstMatch, "It doesn't go on")
        expect(app.staticTexts["3 of 3"].firstMatch, "The last one isn't asked", within: 5)
        go(to: "Cedar")
        expectCard("test payments", "It doesn't go to another")
        go(to: "Falcon")
        press(any("answered-day"), "The first answer is gone")
        press(answer("Tuesday (Recommended)"), "It can't be changed")
        let words = try writeALot("writing-on-the-page")
        press(app.buttons["send-reply"].firstMatch, "It doesn't take words")
        let send = app.buttons["send-answers"].firstMatch
        expect(send, "They can't be sent", within: 5)
        XCTAssertEqual(send.label, "Send 3 answers")
        press(send, "They can't be sent")
        XCTAssertTrue(try until { try heard().contains(#""freeText":"\#(words)""#) }, (try? heard()) ?? "")
        XCTAssertTrue(try heard().contains(#""selected":["Tuesday (Recommended)"]"#))
        XCTAssertTrue(try heard().contains(#""selected":["Blog","Changelog"]"#))
    }

    /// They're above the answers, and open large.
    func testShowsWhatAQuestionIsAbout() throws {
        try begin(at: "Inbox", having: .pictures)
        let pictures = app.buttons.matching(identifier: "question-picture")
        let picture = pictures.firstMatch
        let yes = answer("Approve")
        /// Whether it's between the question and its first answer, and both are in view.
        func expectAbove(_ message: String) {
            XCTAssertTrue(
                until(within: 8) {
                    guard yes.exists, picture.exists, yes.isHittable else { return false }
                    return picture.frame.height >= 100 && picture.frame.minY >= card.frame.maxY - 1
                        && picture.frame.maxY <= yes.frame.minY
                }, "\(message)\n\(app.debugDescription)")
        }

        /// Whether a picture leaves room for all that's below it. Only the Inbox's page scrolls.
        func expectAllInPanel() {
            guard hasPanel else { return }
            let parts = [any("reply"), any("later")]
            XCTAssertTrue(
                until(within: 8) {
                    parts.allSatisfy {
                        $0.exists && $0.isHittable && $0.frame.maxY <= page.frame.maxY
                    }
                }, "The panel cuts them off: \(parts.map(\.frame)) in \(page.frame)")
        }

        expectCard("Is the new start page right?", "Nothing waits")
        expectAbove("The picture isn't there, or takes the room of the answers")
        expectAllInPanel()
        XCTAssertTrue(until { picture.isEnabled }, "It doesn't load")
        XCTAssertEqual(pictures.count, 1)
        try keepPicture("question-one", inBothLooks: true)
        picture.tap()
        expect(any("large-picture"), "It doesn't open", within: 5)
        try keepPicture("question-large")
        app.buttons["close-picture"].firstMatch.tap()
        XCTAssertTrue(any("large-picture").goes(), "It doesn't close")

        go(to: "Willow")
        expectCard("Can these three screens go out?", "It doesn't go there")
        expectAbove("The pictures aren't there, or take the room of the answers")
        expectAllInPanel()
        XCTAssertTrue(until { pictures.count == 3 && picture.isEnabled }, "There are \(pictures.count)")
        XCTAssertEqual(picture.label, "Picture 1 of 3")
        try keepPicture("question-three", inBothLooks: true)
        let second = app.buttons["Picture 2 of 3"].firstMatch
        XCTAssertTrue(second.frame.height > second.frame.width * 2, "It isn't tall: \(second.frame)")
        picture.swipeLeft()
        second.rest()
        second.tap()
        expect(app.staticTexts["2 of 3"].firstMatch, "It doesn't begin with the one tapped", within: 5)
        app.buttons["close-picture"].firstMatch.tap()

        go(to: "Maple")
        expectCard("Does the lost sketch still count?", "It doesn't go there")
        expectAbove("What can't be had leaves no place")
        XCTAssertTrue(until { picture.label == "Picture unavailable" }, picture.label)
        try keepPicture("question-lost")

        go(to: "Comet")
        expectCard("Which icon suits this page?", "It doesn't go there")
        XCTAssertTrue(
            until(within: 8) {
                picture.exists && picture.isEnabled && answer("Teal").exists && answer("Teal").isHittable
            }, "There's no room for both\n\(app.debugDescription)")
        expectAllInPanel()
        try keepPicture("question-both")
    }

    /// The key goes to the thread that asked, and never through the queue.
    func testEntersAKeyFromTheInbox() throws {
        try begin(on: .cedar)
        press(answer("secret"), "There's no way to enter it")
        let key = app.secureTextFields["secret-PAYMENTS_TOKEN"].firstMatch
        expect(key, "The form doesn't open", within: 10)
        let save = app.buttons["add-secrets"].firstMatch
        XCTAssertFalse(save.isEnabled, "It would save nothing")
        key.tap()
        key.typeText("demo-token-1")
        save.tap()
        XCTAssertTrue(key.goes(), "The form stays")
        XCTAssertTrue(
            try heard().contains(#""values":{"PAYMENTS_TOKEN":"demo-token-1"}"#), (try? heard()) ?? "")
        XCTAssertFalse(try heard().contains(#""queue""#), "It went through the queue")
    }

    func testReadsAPlanAndSendsItBack() throws {
        try begin(on: .quill)
        press(answer("plan"), "The plan can't be read")
        let step = app.buttons["Comment on step 2"].firstMatch
        expect(step, "It has no steps", within: 5)
        step.tap()
        let field = app.descendants(matching: .any).matching(identifier: "reply")
            .matching(NSPredicate(format: "placeholderValue BEGINSWITH 'What should change here'"))
            .firstMatch
        expect(field, "There's nowhere to write", within: 5)
        field.tap()
        field.typeText("Keep the shortcuts")
        app.buttons["Done"].firstMatch.tap()
        let back = app.buttons["change-plan"].firstMatch
        expect(back, "It can't go back", within: 5)
        back.tap()
        XCTAssertTrue(
            try until {
                try heard().contains(
                    #"> 2. Let the toolbar talk to it only through EditorCommands.\nKeep the shortcuts"#)
            }, (try? heard()) ?? "")
    }

    /// Only the one thing goes, and not its thread with the rest of the card.
    func testPutsOffOneThing() throws {
        try begin(on: .lantern)
        expectCard("Publish the new guide", "It isn't in front")
        press(any("later"), "It can't wait")
        press(
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tomorrow'")).firstMatch,
            "There are no times")
        XCTAssertTrue(until { !any("pile-Lantern").exists }, "It's still there")
        XCTAssertTrue(try heard().contains(#""action":"later""#), (try? heard()) ?? "")

        go(to: "For you")
        let ends = app.descendants(matching: .any).matching(identifier: "loose-end")
        XCTAssertTrue(until { ends.count == 3 }, "The rest went along: \(ends.count)")
        ends.firstMatch.swipeLeft()
        press(app.buttons["Tomorrow"].firstMatch, "A swipe doesn't offer to put it off")
        XCTAssertTrue(until { ends.count == 2 }, "It's still there")

        // Beside a list, that has a line for it as well, over the page.
        let line = app.buttons[hasPanel ? "put-off" : "up-next-returning"].firstMatch
        showList()
        #if os(visionOS)
            // It's below the pile, where the list leaves it out until it's in view.
            any("pile").swipeUp()
        #endif
        XCTAssertTrue(
            until(within: 20) {
                if line.exists, line.label.contains("2 decisions snoozed") { return true }
                // The server puts it off after five seconds. Coming to a list has the app ask at
                // once, and not only every ten.
                if !hasPanel { for tab in ["Work", "Inbox"] { choose(tab: tab) } }
                return false
            }, "It doesn't say what's snoozed")
        if !line.isHittable { reach(line, in: app.windows.firstMatch) }
        try keepPicture("put-off")
        press(line, "It's out of reach")
        let back = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Wake '"))
        XCTAssertTrue(until { back.count == 2 }, "They aren't listed")
        back.firstMatch.tap()
        XCTAssertTrue(until { back.count == 1 }, "It stays put off")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(try heard().contains(#""returned""#), (try? heard()) ?? "")
    }

    func testTicksOffSmallThings() throws {
        try begin(on: .you)
        let ends = app.descendants(matching: .any).matching(identifier: "loose-end")
        XCTAssertTrue(until { ends.count == 3 }, "There are \(ends.count)")
        ends.firstMatch.tap()
        XCTAssertTrue(until { isTicked(ends.firstMatch) }, "It isn't ticked off")
        XCTAssertEqual(ends.count, 3, "It's gone at once")
        ends.firstMatch.tap()
        XCTAssertTrue(until { !isTicked(ends.firstMatch) }, "The tick can't be taken back")
        XCTAssertTrue(try heard().contains(#""undone""#))

        ends.element(boundBy: 1).swipeLeft()
        press(app.buttons["Hand back"].firstMatch, "A swipe doesn't offer to hand it back")
        XCTAssertTrue(until { ends.count == 2 }, "It's still there")
        XCTAssertTrue(try heard().contains(#""action":"handBack""#))
    }

    func testAllowsACommand() throws {
        try begin(on: .fern)
        press(app.buttons["whole-command"].firstMatch, "A long command can't be read")
        expect(app.buttons["Close"].firstMatch, "It doesn't open", within: 10)
        expect(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'clean and warm again'"))
                .firstMatch, "It's still cut short", within: 5)
        app.buttons["Close"].firstMatch.tap()
        press(answer("deny"), "It can't be refused")
        XCTAssertTrue(try until { try heard().contains(#""action":"deny""#) }, (try? heard()) ?? "")
    }

    func testIsCalmWhenNothingWaits() throws {
        try begin(at: "Inbox", having: .calm)
        let calm = any("nothing-waits")
        expect(calm, "It doesn't say that nothing waits")
        let next = { self.app.buttons.matching(identifier: $0) }
        let autos = app.descendants(matching: .any).matching(identifier: "up-next-automation")
        XCTAssertTrue(until { next("up-next-run").count > 2 }, "It doesn't say who's at work")
        let others = app.buttons["up-next-others"].firstMatch
        if others.exists { XCTAssertTrue(others.label.contains("other"), others.label) }
        XCTAssertTrue(
            until(within: 10) { autos.count == 4 },
            "There are \(autos.count) automations")
        let waking = app.buttons["up-next-waking"].firstMatch
        XCTAssertTrue(waking.label.contains("wakes by"), waking.label)
        try keepPicture("up-next")
        let snoozed = app.buttons["snoozed"].firstMatch
        expect(snoozed, "It doesn't say what's snoozed", within: 10)
        snoozed.tap()
        XCTAssertTrue(
            until { app.buttons["Snoozed"].firstMatch.isSelected }, "It doesn't lead to what's snoozed")
    }

    /// For someone to look at, if TEST_RUNNER_BB_PICTURES names a folder.
    func keepPicture(_ name: String, inBothLooks: Bool = false) throws {
        guard let folder = ProcessInfo.processInfo.environment["BB_PICTURES"] else { return }
        #if os(iOS)
            if inBothLooks {
                XCUIDevice.shared.appearance = .dark
                RunLoop.current.run(until: .now + 1)
                try keepPicture("\(name)-dark")
                XCUIDevice.shared.appearance = .light
                RunLoop.current.run(until: .now + 1)
            }
        #endif
        #if os(visionOS)
            // XCTest takes no pictures there. This is the time for `simctl io screenshot`.
            if !folder.isEmpty { RunLoop.current.run(until: .now + 4) }
        #else
            let device = UIDevice.current.userInterfaceIdiom == .pad ? "pad" : "phone"
            try app.screenshot().pngRepresentation.write(
                to: URL(filePath: folder).appending(path: "\(device)-\(name).png"))
        #endif
    }
}
