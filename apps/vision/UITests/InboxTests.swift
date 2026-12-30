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
        let strip = app.scrollViews["What waits"].firstMatch
        for _ in 0..<12 {
            // Asking whether one out of sight can be tapped would fail the test.
            let middle = inPile.frame.midX
            if !strip.exists || middle > 60 && middle < strip.frame.width * 0.7 { break }
            // An iPhone Duo has its buttons over the last fifth.
            let way = middle < 60 ? -0.3 : 0.3
            strip.coordinate(withNormalizedOffset: CGVector(dx: 0.4 + way, dy: 0.5)).press(
                forDuration: 0.05,
                thenDragTo: strip.coordinate(withNormalizedOffset: CGVector(dx: 0.4 - way, dy: 0.5)),
                withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        inPile.tap()
    }

    func testAnswersCardAfterCard() throws {
        try begin(at: "Inbox", having: .queue)
        expectCard("Main fails, 4 workers have stopped", "What stands still isn't first")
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

    func testAnswersInOnesOwnWords() throws {
        try begin(at: "Inbox", having: .queue)
        expectCard("Main fails", "Nothing waits")
        go(to: "Harbor")
        expectCard("Which teal", "It doesn't go there")
        let field = any("reply")
        press(field, "There's nowhere to write")
        field.typeText("Orange")
        // What was begun waits while one looks at another card.
        go(to: "Falcon")
        expectCard("release 3.2", "It doesn't go there")
        go(to: "Harbor")
        XCTAssertTrue(until { field.value as? String == "Orange" }, "It forgot what was begun")
        press(app.buttons["send-reply"].firstMatch, "It can't be sent")
        XCTAssertTrue(try until { try heard().contains(#""text":"Orange""#) }, (try? heard()) ?? "")
    }

    /// Whether the field below the card or on the page, and its button, stay over the keyboard.
    func testKeepsWhatOneWritesOverTheKeyboard() throws {
        try begin(at: "Inbox", having: .queue)
        expectCard("Main fails", "Nothing waits")
        let field = any("reply")
        let send = app.buttons["send-reply"].firstMatch
        func expectInView(_ picture: String) throws {
            press(field, "There's nowhere to write")
            waitForKeyboardToSettle()
            let height = field.frame.height
            field.typeText(String(repeating: "Tell the other thread what is still missing. ", count: 6))
            XCTAssertTrue(until { field.frame.height > height * 2 }, "It doesn't grow")
            let keyboard = app.keyboards.firstMatch
            XCTAssertTrue(
                until {
                    let end = keyboard.exists ? keyboard.frame.minY : app.frame.maxY
                    return field.frame.maxY <= end && send.isHittable && send.frame.maxY <= end
                }, "The keyboard covers it: \(field.frame), \(send.frame), \(keyboard.frame)")
            try keepPicture(picture)
        }
        go(to: "Harbor")
        expectCard("Which teal", "It doesn't go there")
        try expectInView("writing-below")

        go(to: "Falcon")
        press(answer("Thursday"), "The first question isn't there")
        press(answer("Blog"), "It doesn't go on to the second")
        press(app.buttons["next-question"].firstMatch, "It doesn't go on")
        expect(app.staticTexts["3 of 3"].firstMatch, "The last one isn't asked", within: 5)
        try expectInView("writing-on-the-page")
    }

    func testAnswersSeveralQuestions() throws {
        try begin(at: "Inbox", having: .queue)
        expectCard("Main fails", "Nothing waits")
        go(to: "Falcon")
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
        let field = any("reply")
        press(field, "There's nowhere to write")
        field.typeText("Everyone")
        waitForKeyboardToSettle()
        app.buttons["send-reply"].firstMatch.rest()
        press(app.buttons["send-reply"].firstMatch, "It doesn't take words")
        let send = app.buttons["send-answers"].firstMatch
        expect(send, "They can't be sent", within: 5)
        XCTAssertEqual(send.label, "Send 3 answers")
        press(send, "They can't be sent")
        XCTAssertTrue(try until { try heard().contains(#""freeText":"Everyone""#) }, (try? heard()) ?? "")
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

    /// What's drawn on one goes along with the answer.
    func testDrawsOnADesign() throws {
        try begin(at: "Inbox", having: .queue)
        expectCard("Main fails", "Nothing waits")
        go(to: "Harbor")
        press(app.buttons["design"].firstMatch, "The design doesn't open")
        let take = app.buttons["take"].firstMatch
        XCTAssertTrue(until { take.exists && take.label == "Take Teal #14B8A6" }, "Another one opens")
        app.buttons["Mint #5AD8B4"].firstMatch.tap()
        XCTAssertTrue(until { take.label == "Take Mint #5AD8B4" }, take.label)
        press(app.buttons["draw"].firstMatch, "There's no way to draw")
        // On Vision Pro the tools have an end and a way back of their own.
        #if os(visionOS)
            let done = app.buttons["Done"].firstMatch
        #else
            let done = app.buttons["finish-drawing"].firstMatch
        #endif
        expect(done, "Drawing doesn't begin", within: 5)
        let design = app.descendants(matching: .any)["design-1"].firstMatch
        #if os(iOS)
            let undo = app.buttons["undo-drawing"].firstMatch
            XCTAssertFalse(undo.isEnabled, "There's something drawn already")
            design.swipeRight(velocity: .slow)
            XCTAssertTrue(until { undo.isEnabled }, "Nothing is drawn")
        #else
            design.swipeRight(velocity: .slow)
        #endif
        done.tap()
        press(take, "It can't be taken")
        XCTAssertTrue(
            try until(within: 20) { try heard().contains(#""values":["Mint #5AD8B4"]"#) }, (try? heard()) ?? "")
        XCTAssertTrue(try heard().contains(#""text":"I drew on Mint #5AD8B4.""#), (try? heard()) ?? "")
        XCTAssertTrue(try heard().contains(#""pictures":[{"path""#), (try? heard()) ?? "")
    }

    #if os(visionOS)
        /// The question stays in the main window while the person draws in another.
        func testTakesALastDrawingAlongFromTheMainWindow() throws {
            try begin(at: "Inbox", having: .queue)
            expectCard("Main fails", "Nothing waits")
            go(to: "Harbor")
            press(app.buttons["design"].firstMatch, "The design doesn't open")
            press(app.buttons["draw"].firstMatch, "There's no way to draw")
            expect(app.buttons["Done"].firstMatch, "Drawing doesn't begin", within: 5)
            app.descendants(matching: .any)["design-0"].firstMatch.swipeRight(velocity: .slow)
            press(answer("Teal #14B8A6"), "The main window has no answers")
            // First the picture is drawn and sent.
            XCTAssertTrue(
                try until(within: 20) { try heard().contains(#""values":["Teal #14B8A6"]"#) },
                (try? heard()) ?? "")
            XCTAssertTrue(try heard().contains(#""pictures":[{"path""#), (try? heard()) ?? "")
        }
    #endif

    /// The key goes to the thread that asked, and never through the queue.
    func testEntersAKeyFromTheInbox() throws {
        try begin(at: "Inbox", having: .queue)
        expectCard("Main fails", "Nothing waits")
        go(to: "Cedar")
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
        try begin(at: "Inbox", having: .queue)
        expectCard("Main fails", "Nothing waits")
        go(to: "Quill")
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

    /// Both ways to go on are one tap away.
    func testDismissesAStep() throws {
        try begin(at: "Inbox", having: .queue)
        expectCard("Main fails", "Nothing waits")
        go(to: "Lantern")
        expectCard("Publish the new guide", "It isn't in front")
        expect(answer("run"), "It can't be started", within: 5)
        try keepPicture("step", inBothLooks: true)
        press(answer("handBack"), "It can't be dismissed")
        XCTAssertTrue(until { !any("pile-Lantern").exists }, "It's still there")
        XCTAssertTrue(try heard().contains(#""action":"handBack""#))
    }

    /// Only the one thing goes, and not its thread with the rest of the card.
    func testPutsOffOneThing() throws {
        try begin(at: "Inbox", having: .queue)
        expectCard("Main fails", "Nothing waits")
        go(to: "Lantern")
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

        let line = app.buttons["put-off"].firstMatch
        showList()
        #if os(visionOS)
            // It's below the pile, where the list leaves it out until it's in view.
            any("pile").swipeUp()
        #endif
        XCTAssertTrue(
            until(within: 20) { line.exists && line.label.contains("2 decisions snoozed") },
            "It doesn't say what's snoozed")
        press(line, "It's out of reach")
        let back = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Wake '"))
        XCTAssertTrue(until { back.count == 2 }, "They aren't listed")
        back.firstMatch.tap()
        XCTAssertTrue(until { back.count == 1 }, "It stays put off")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(try heard().contains(#""returned""#), (try? heard()) ?? "")
    }

    func testTicksOffSmallThings() throws {
        try begin(at: "Inbox", having: .queue)
        expectCard("Main fails", "Nothing waits")
        go(to: "For you")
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

    /// A thread opened from their page is in front of it, and their row leads back.
    func testReturnsToSmallThings() throws {
        try begin(at: "Inbox", having: .queue)
        expectCard("Main fails", "Nothing waits")
        go(to: "For you")
        let end = app.descendants(matching: .any).matching(identifier: "loose-end").firstMatch
        expect(end, "They aren't there")
        end.press(forDuration: 1.2)
        press(app.buttons["Open thread"].firstMatch, "Its thread can't be opened")
        XCTAssertTrue(end.goes(), "The thread doesn't open")
        // A narrow window shows either the thread or the list.
        let back = app.buttons["BackButton"].firstMatch
        if back.exists && !any("pile-For you").exists { back.tap() }
        go(to: "For you")
        expect(end, "Their row doesn't lead back")
    }

    /// The line that names its thread opens it, and ticks nothing off.
    func testOpensTheThreadOfASmallThing() throws {
        try begin(at: "Inbox", having: .queue)
        expectCard("Main fails", "Nothing waits")
        go(to: "For you")
        let end = any("loose-end")
        expect(end, "They aren't there")
        press(app.buttons["loose-end-thread"].firstMatch, "Its thread isn't named")
        XCTAssertTrue(end.goes(), "The thread doesn't open")
        XCTAssertFalse(try heard().contains(#""action":"done""#), "It was ticked off")
    }

    func testAllowsACommand() throws {
        try begin(at: "Inbox", having: .queue)
        expectCard("Main fails", "Nothing waits")
        go(to: "Fern")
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

    /// The list of threads has neither: one was archived, the other is gone.
    func testOpensTheArchivedThreadOfAnAutomation() throws {
        try begin(at: "Inbox", having: .calm)
        let named = { (name: String) in NSPredicate(format: "label BEGINSWITH %@", name) }
        let archived = app.buttons.matching(named("Measure again, Measure the contrast of all pages")).firstMatch
        expect(archived, "It doesn't say in which thread", within: 10)
        XCTAssertFalse(
            app.buttons.matching(named("Water the plants")).firstMatch.exists,
            "One without a thread looks like it leads there")
        archived.tap()
        XCTAssertTrue(archived.goes(), "It doesn't lead to the thread")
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

    func testSaysWhatComesBelowAFewSmallThings() throws {
        try begin(at: "Inbox", having: .things)
        let ends = app.descendants(matching: .any).matching(identifier: "loose-end")
        XCTAssertTrue(until(within: 10) { ends.count > 0 }, "The small things aren't there")
        let run = app.buttons["up-next-run"].firstMatch
        expect(run, "It doesn't say who's at work", within: 10)
        XCTAssertFalse(any("card").exists, "The card takes the room")
        try keepPicture("up-next-things")
        run.tap()
        XCTAssertTrue(run.goes(), "It doesn't lead to the thread")
    }

    /// A server whose plugin has no queue yet, and one without the plugin.
    func testHasOneInboxWithAnyServer() throws {
        try begin(at: "Inbox")
        expectCard("Stopped halfway", "What stands still isn't first")
        press(answer("continue"), "It can't be told to go on")
        expectCard("usage limit reached", "It doesn't go on to what failed")
        go(to: "Review the release notes")
        press(answer("yes"), "The question has no answers")
        expect(app.buttons["undo-answer"].firstMatch, "It can't be taken back", within: 5)

        try begin(at: "Inbox", having: .none)
        expectCard("Upgrade the iOS build", "A thread that failed isn't there")
        if !hasPanel { press(answer("thread"), "It doesn't lead to the thread") }
        expect(threadTitle, "The thread doesn't open")
    }
}
