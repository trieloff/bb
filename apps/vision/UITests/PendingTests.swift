import XCTest

/// Answers agents and changes the queue, which the stand-in server has only
/// once a test asks for them.
extension SmokeTests {
    private var askCard: XCUIElement { app.otherElements["ask"].firstMatch }
    private func choice(_ title: String) -> XCUIElement { app.buttons[title].firstMatch }

    func testAnswersAnAgent() throws {
        try begin(in: .toggle, waitingWith: Pending())
        startWriting()
        app.typeText("Half a thought")
        try change(.toggle, to: Pending(asks: ["question", "approval"]))
        expect(choice("In the settings"), "The question doesn't show up")
        XCTAssertTrue(messageBox.goes(), "The message box stays")
        choice("In the settings").tap()
        expect(choice("Allow once"), "The next request doesn't show up")
        choice("Allow once").tap()
        expect(messageBox, "The message box doesn't come back")
        XCTAssertEqual(messageBox.value as? String, "Half a thought")
        let heard = try heard()
        XCTAssertTrue(heard.contains(#""selected":["In the settings"]"#), heard)
        XCTAssertTrue(heard.contains("allow_once"), heard)
        startWriting()
    }

    func testAnswersSeveralQuestionsAtOnce() throws {
        try begin(in: .toggle, waitingWith: Pending(asks: ["questions"]))
        expect(choice("Home"), "The questions don't show up")
        let send = choice("Send answers")
        XCTAssertFalse(send.isEnabled)
        choice("In the header").tap()
        choice("Home").tap()
        choice("Help").tap()
        XCTAssertTrue(send.isEnabled, "The optional question holds the answers up")
        send.tap()
        expect(messageBox, "The message box doesn't come back")
        let heard = try heard()
        XCTAssertTrue(heard.contains(#""selected":["Home","Help"]"#), heard)
    }

    func testAddsSecretsAndLeavesOtherFormsToThePage() throws {
        try begin(in: .toggle, waitingWith: Pending(asks: ["secrets"]))
        expect(choice("Enter…"), "The request for secrets doesn't show up")
        XCTAssertTrue(messageBox.goes(), "The message box stays")
        choice("Enter…").tap()
        let key = app.secureTextFields["secret-MAIL_API_KEY"].firstMatch
        expect(key, "There's nowhere to enter the first one")
        let add = app.buttons["add-secrets"].firstMatch
        XCTAssertFalse(add.isEnabled)
        key.tap()
        key.typeText("demo-key-1\n")
        app.secureTextFields["secret-PAYMENTS_TOKEN"].firstMatch.typeText("demo-token-2")
        XCTAssertTrue(add.isEnabled, "It isn't enough")
        add.tap()
        expect(messageBox, "The message box doesn't come back")
        let answer = #"{"respond":{"value":{"values":{"MAIL_API_KEY":"demo-key-1","#
            + #""PAYMENTS_TOKEN":"demo-token-2"}}}}"#
        var heard = try heard()
        XCTAssertTrue(heard.contains(answer), heard)

        try change(.toggle, to: Pending(asks: ["secrets"]))
        expect(choice("Decline"), "The next request doesn't show up")
        choice("Decline").tap()
        expect(messageBox, "The message box doesn't come back")
        heard = try self.heard()
        XCTAssertTrue(heard.contains(#""cancel""#), heard)

        try change(.toggle, to: Pending(asks: ["form"]))
        XCTAssertTrue(messageBox.goes(within: 8), "The box covers the page's form")
        XCTAssertFalse(askCard.comes(within: 1), "The app asks as well")
    }

    func testChangesTheQueue() throws {
        try begin(in: .checkout, waitingWith: Pending(queue: ["next", "later"]))
        openPill("queue")
        let queued = app.buttons.matching(identifier: "Queued message")
        expect(app.staticTexts["Then check the contrast of the links"].firstMatch, "There's no queue")
        XCTAssertEqual(queued.count, 2)

        queued.firstMatch.tap()
        expect(menuItem("Edit…"), "The queued message has no menu", within: 5)
        chooseMenuItem("Edit…")
        let editor = app.textViews["edited-text"].firstMatch
        expect(editor, "The message can't be edited", within: 5)
        editor.tap()
        app.typeText(" too")
        app.buttons["Save"].firstMatch.tap()
        let edited = app.staticTexts.matching(
            NSPredicate(format: "label ENDSWITH %@", " too")
        ).firstMatch
        expect(edited, "The edit isn't there")

        queued.firstMatch.tap()
        expect(menuItem("Delete"), "The queued message has no menu", within: 5)
        chooseMenuItem("Delete")
        XCTAssertTrue(edited.goes(), "It wasn't deleted")
        XCTAssertEqual(queued.count, 1)
        queued.firstMatch.tap()
        chooseMenuItem("Delete")
        XCTAssertTrue(app.buttons["Close"].firstMatch.goes(), "The empty list stays")
        XCTAssertTrue(pill("queue").goes(), "The pill stays without a message")
    }

    /// What the person sent stays in sight with the reason it waits, and can go anyway.
    func testSaysWhyAMessageWaits() throws {
        try begin(in: .checkout, waitingWith: Pending(queue: ["held"]))
        let held = app.otherElements["held"].firstMatch
        expect(held, "The message isn't in the conversation")
        expect(held.staticTexts["Then check the contrast of the links"].firstMatch, "It says something else")
        expect(held.staticTexts["Demo Mac is busy (CPU 96% busy)"].firstMatch, "It doesn't say why it waits")
        held.buttons["Send now"].firstMatch.tap()
        XCTAssertTrue(held.goes(within: 10), "It still waits")
    }

    /// They look as they will once they're sent, not like the person's own.
    func testTellsWhoseMessagesWait() throws {
        try begin(in: .checkout, waitingWith: Pending(queue: ["timer", "held", "timer", "report"]))
        let held = app.otherElements.matching(identifier: "held")
        let timer = held.firstMatch
        expect(timer, "The automation's message isn't in the conversation")
        expect(timer.staticTexts["Nightly look"].firstMatch, "It doesn't say which automation it is", within: 5)
        XCTAssertFalse(
            timer.staticTexts.matching(NSPredicate(format: "label CONTAINS 'auto_demo1'")).firstMatch.exists,
            "It shows what's only for the agent")
        XCTAssertEqual(held.count, 3, "Those that come together aren't")
        let reason = conversation.staticTexts.matching(
            NSPredicate(format: "label == 'Demo Mac is busy (CPU 96% busy)'"))
        XCTAssertEqual(reason.count, 1, "It doesn't say once why they wait")
        let cards = held.element(boundBy: 2).buttons.matching(identifier: "letter-card")
        expect(cards.firstMatch, "Two in a row aren't cards")
        XCTAssertEqual(cards.element(boundBy: 1).label, DemoThread.search.title)
        openPill("queue")
        let rows = app.otherElements.matching(identifier: "queued-message")
        expect(rows.firstMatch.staticTexts["Nightly look"].firstMatch, "The queue doesn't say whose it is")
        let sender = rows.staticTexts[DemoThread.search.title].firstMatch
        // It may be further down.
        if !sender.waitForExistence(timeout: 2) { rows.firstMatch.swipeUp() }
        expect(sender, "It doesn't say who wrote it")
    }

    /// A tap still opens the menu, before and after. XCTest can't tap beside one on
    /// visionOS.
    func testHoldsThePlusForPhotos() throws {
        try begin(in: .checkout)
        let add = app.buttons["composer-add"].firstMatch
        expect(add, "The message box has no plus")
        #if os(iOS)
            add.tap()
            expect(menuItem("Photos"), "A tap doesn't open the menu", within: 5)
            // Until then it takes no taps beside it.
            menuItem("Photos").rest()
            // Where nothing else is, as what's there may be tapped too.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.72)).tap()
            XCTAssertTrue(menuItem("Photos").goes() && until { add.isHittable }, "The menu stays")
        #endif
        add.press(forDuration: 1.2)
        let cancel = app.buttons.matching(NSPredicate(format: "label IN[c] {'Cancel', 'Close'}")).firstMatch
        expect(cancel, "The photos don't open", within: 15)
        XCTAssertFalse(menuItem("Mention").exists, "It opens the menu too")
        // It takes no taps while it comes up.
        let isClosed = until(within: 15) {
            if cancel.exists { cancel.tap() }
            return cancel.goes(within: 2)
        }
        XCTAssertTrue(isClosed && until { add.isHittable }, "The photos stay")
        add.tap()
        expect(menuItem("Photos"), "The menu doesn't open any more", within: 5)
    }

    func testSendsWaitingMessagesTogether() throws {
        try begin(in: .checkout, waitingWith: Pending(queue: ["next", "later"]))
        openPill("queue")
        let queued = app.buttons.matching(identifier: "Queued message")
        expect(queued.element(boundBy: 1), "There's no queue")
        queued.element(boundBy: 1).tap()
        expect(menuItem("Send with those above"), "It can't go with the other", within: 5)
        chooseMenuItem("Send with those above")
        XCTAssertTrue(
            until { (try? heard().contains("groupBoundaryQueuedMessageId")) == true },
            "The server wasn't asked")
    }

    func testLooksIntoTheWork() throws {
        try begin(
            in: .search, waitingWith: Pending(work: ["todos", "workflow", "command", "agents"]))
        let todos = app.buttons["work"].firstMatch
        expect(todos, "Nothing tells how far the to-do list is")
        XCTAssertTrue(todos.label.contains("To-do 1 of 4"), todos.label)
        todos.tap()
        expect(app.staticTexts["Add the dark set"].firstMatch, "The to-do list doesn't open", within: 5)
        app.buttons["Close"].firstMatch.tap()

        XCTAssertTrue(pill("jobs").label.contains("2 jobs"), pill("jobs").label)
        openPill("agents")
        expect(app.staticTexts["Check the contrast"].firstMatch, "The agent isn't there", within: 5)
        app.buttons["Close"].firstMatch.tap()

        // The pills keep up with the thread.
        try change(.search, to: Pending(work: ["command"]))
        XCTAssertTrue(pill("agents").goes(within: 10), "The agent stays")
        XCTAssertTrue(todos.goes(), "The to-do list stays")
        openPill("jobs")
        let stop = app.buttons["Stop Serve the preview"].firstMatch
        expect(stop, "The command can't be stopped", within: 5)
        stop.tap()
        XCTAssertTrue(pill("jobs").goes(within: 10), "The command isn't gone")
        XCTAssertTrue(stop.goes(), "What tells of it stays")
        let heard = try heard()
        XCTAssertTrue(heard.contains(#""stop":"item_preview""#), heard)
    }

    /// In the menu that adds things, which says what's chosen.
    func testChangesWhatTheAgentMayDo() throws {
        try begin(in: .search)
        startWriting()
        choose("Permission mode", saying: "Edits", "Full Access")
        choose("Reasoning", saying: "", "Low")
        choose("Model", saying: "GPT-5.6-Sol", "GPT-5.6-Luna")
        openMenu()
        XCTAssertTrue(setting("Permission mode").label.contains("Full"), setting("Permission mode").label)
        XCTAssertTrue(setting("Model").label.contains("GPT-5.6-Luna"), setting("Model").label)

        let memory = setting("Memory")
        XCTAssertTrue(memory.label.contains("5"), memory.label)
        memory.tap()
        let full = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "5\\s?% full")
        ).firstMatch
        expect(full, "The memory doesn't open", within: 5)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(full.goes(), "It stays open")

        // It goes out with the next message.
        startWriting()
        app.typeText("Use the smaller index")
        app.buttons["send-message"].firstMatch.tap()
        XCTAssertTrue(until(within: 10) { message.isEmpty }, "It stays")
        let sent = try sentToServer()
        XCTAssertTrue(sent.contains(#""model":"gpt-5.6-luna""#), sent)
        XCTAssertTrue(sent.contains(#""permissionMode":"full""#), sent)
    }

    private func sentToServer() throws -> String { String(decoding: try ask("sent"), as: UTF8.self) }

    /// Held, the arrow has the other ways to send while the agent works.
    func testSendsAnotherWay() throws {
        try begin(in: .search, waitingWith: Pending(isBusy: true))
        startWriting()
        app.typeText("Use the smaller index")
        let send = app.buttons["send-message"].firstMatch
        XCTAssertTrue(until { ["Queue", "Steer now"].contains(send.label) }, "It says \(send.label)")
        let other = send.label == "Queue" ? "Steer now" : "Queue"
        send.press(forDuration: 1)
        let way = menuItem(other)
        expect(way, "The other way isn't offered", within: 5)
        XCTAssertTrue(menuItem("Stop").exists, "With a text there's no way to stop the agent")
        #if os(iOS)
            // On Vision Pro nothing but the menu can be read while it's open.
            XCTAssertEqual(message, "Use the smaller index", "Letting go sent it")
        #endif
        way.tap()
        XCTAssertTrue(until(within: 10) { message == "" }, "It stays")
        let sent = #""sent":"Use the smaller index","mode":"\#(other == "Queue" ? "queue" : "steer")-if-active""#
        let isSent = try until { try heard().contains(sent) }
        let heard = try heard()
        XCTAssertTrue(isSent, "It went out as \(heard)")
    }

    #if os(iOS)
        /// Whatever opens from the box, whoever is writing goes on after it.
        func testKeepsTheKeyboard() throws {
            try begin(in: .search, waitingWith: Pending(isBusy: true))
            startWriting()
            app.typeText("Use the smaller index")
            let keyboard = app.keyboards.firstMatch
            expect(keyboard, "There's no keyboard", within: 5)

            openMenu()
            setting("Memory").tap()
            expect(app.buttons["Close"].firstMatch, "The memory doesn't open", within: 5)
            app.buttons["Close"].firstMatch.tap()
            expect(keyboard, "It's gone after the memory", within: 5)

            openMenu()
            let mention = app.buttons["Mention"].firstMatch
            expect(mention, "The menu doesn't open", within: 5)
            // Beside the menu.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.3)).tap()
            XCTAssertTrue(mention.goes(), "The menu stays")
            expect(keyboard, "It's gone after the menu", within: 5)

            app.buttons["send-message"].firstMatch.tap()
            XCTAssertTrue(until(within: 10) { message == "" }, "It stays")
            RunLoop.current.run(until: .now.addingTimeInterval(1))
            XCTAssertTrue(keyboard.exists, "It's gone after sending")

            openDetails()
            // An iPad has them beside the thread.
            if UIDevice.current.userInterfaceIdiom == .phone {
                XCTAssertTrue(keyboard.goes(), "It lies over the details")
            }
        }
    #endif

    /// That it sleeps is said beside the others, and ends from there.
    func testHasOneRowWhileAThreadSleeps() throws {
        try begin(undoTime: 1, having: .calm)
        choose("Snooze", for: DemoThread.search.title)
        try change(.search, to: Pending(work: ["agents"]))
        choose(scope: "Snoozed")
        thread(DemoThread.search.title).tap()
        expect(pill("agents"), "Nothing says who works", within: 10)
        // With a button of its own where there's room.
        let wide = app.otherElements["strip-snoozed"].firstMatch
        let sleep = pill("snooze")
        XCTAssertTrue(until { wide.exists || sleep.exists }, "Nothing says that it sleeps")
        pill("agents").rest()
        let row = (wide.place ?? sleep.place)?.midY ?? 0
        XCTAssertEqual(row, pill("agents").frame.midY, accuracy: 4, "There are two rows")
        if wide.exists {
            wide.buttons["Wake"].firstMatch.tap()
        } else {
            sleep.tap()
            chooseMenuItem("Wake")
        }
        XCTAssertTrue(until { !wide.exists && !sleep.exists }, "It sleeps on")
        XCTAssertTrue(pill("agents").exists, "The others go as well")
    }

    /// One of those above the message box.
    private func pill(_ name: String) -> XCUIElement {
        app.descendants(matching: .any)["pill-\(name)"].firstMatch
    }

    private func openPill(_ name: String) {
        expect(pill(name), "There's no pill for it")
        // It says more once others go, and takes no taps while it changes.
        pill(name).rest()
        pill(name).tap()
        expect(app.buttons["Close"].firstMatch, "It doesn't open", within: 5)
    }

    private func openMenu() {
        let add = app.buttons["composer-add"].firstMatch
        XCTAssertTrue(until { add.isHittable }, "Something lies over the box")
        add.tap()
        expect(menuItem("Mention"), "The menu doesn't open", within: 5)
        menuItem("Mention").rest()
    }

    /// In the menu of the plus button.
    private func setting(_ name: String) -> XCUIElement {
        app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name))
            .firstMatch
    }

    /// Chooses something else for one of them.
    private func choose(_ name: String, saying choice: String, _ next: String) {
        openMenu()
        let item = setting(name)
        expect(item, "The menu has no “\(name)”", within: 5)
        XCTAssertTrue(choice.isEmpty || item.label.contains(choice), item.label)
        item.tap()
        expect(setting(next), "There is no \(next)", within: 5)
        setting(next).rest()
        setting(next).tap()
        XCTAssertTrue(setting(next).goes(), "The menu stays")
    }

    func testPicksAProject() throws {
        try begin(inACrowd: true)
        app.buttons["New thread"].firstMatch.tap()
        let projects = app.buttons.matching(identifier: "project")
        expect(projects.firstMatch, "The projects don't show up")
        XCTAssertTrue(until { projects.count > 4 }, "There are only \(projects.count)")
        let none = projects["No project"].firstMatch
        none.tap()
        XCTAssertTrue(until { none.isSelected }, "It isn't chosen")
        let demo = projects["demo-app"].firstMatch
        demo.tap()
        XCTAssertTrue(until { demo.isSelected && !none.isSelected })

        app.buttons["Place"].firstMatch.tap()
        expect(menuItem("New worktree"), "The places don't show up", within: 5)
        chooseMenuItem("New worktree")
        let branch = startingWith("Branch")
        expect(branch, "It can't begin from a branch", within: 5)
        branch.tap()
        let release = app.buttons["release/7.2"].firstMatch
        expect(release, "The branches don't show up", within: 5)
        release.rest()
        release.tap()
        XCTAssertTrue(until { branch.exists && branch.label.contains("release/7.2") }, "It isn't chosen")

        startWriting()
        XCTAssertGreaterThan(
            messageBox.frame.minY, demo.frame.maxY, "The box isn't below the projects")
        app.typeText("Dark receipts")
        app.buttons["send-message"].firstMatch.tap()
        expect(conversation, "The new thread doesn't open")
        let heard = try heard()
        XCTAssertTrue(heard.contains(#""began":"Dark receipts""#), heard)
        XCTAssertTrue(heard.contains(#""branch":{"kind":"named","name":"release\/7.2"}"#)
            || heard.contains(#""branch":{"kind":"named","name":"release/7.2"}"#), heard)
    }

    private func startingWith(_ words: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch
    }

    /// The message is back in the box, for another try.
    func testTakesBackWhatCannotBeSent() throws {
        try begin(in: .search)
        startWriting()
        app.typeText("Deploy a preview")
        app.buttons["send-message"].firstMatch.tap()
        expect(app.staticTexts["The host is offline"].firstMatch, "Nothing says why", within: 5)
        XCTAssertEqual(message, "Deploy a preview")
        XCTAssertFalse(
            conversation.staticTexts["Deploy a preview"].firstMatch.exists, "It looks sent")
    }

    #if os(iOS)
        /// Beside the list, where it stays in view.
        func testKeepsTheBoxFromThreadToThread() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "The list hides the box.")
            layDown()
            try begin()
            listed(DemoThread.search.title).tap()
            expect(messageBox, "The message box doesn't show up")
            for next in [DemoThread.checkout, .toggle] {
                listed(next.title).tap()
                let isThere = app.navigationBars[next.title].firstMatch
                XCTAssertFalse(
                    until(within: 3) { !messageBox.exists }, "The box goes on the way")
                XCTAssertTrue(isThere.exists, "The thread didn't open")
                XCTAssertTrue(
                    until { messageBox.label.contains(next.title) }, messageBox.label)
            }
        }

        /// The box stays as the thread below it changes, and what's written in it goes
        /// to the one that's there now.
        func testWritesToTheThreadInFront() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "The list hides the box.")
            try begin()
            let send = app.buttons["send-message"].firstMatch
            func open(_ thread: DemoThread) {
                listed(thread.title).tap()
                // The list goes to its selection as the keyboard comes.
                isListAtTop = false
                XCTAssertTrue(
                    until { messageBox.exists && messageBox.label.contains(thread.title) },
                    "“\(thread.title)” doesn't open")
            }
            func words(for thread: DemoThread) -> String { "For \(thread.title)" }
            for thread in [DemoThread.toggle, .checkout] {
                open(thread)
                XCTAssertEqual(message, "", "It has the words of the one before")
                startWriting()
                app.typeText(words(for: thread))
                XCTAssertTrue(until { send.isEnabled }, "It can't be sent to “\(thread.title)”")
            }
            for thread in [DemoThread.toggle, .checkout] {
                open(thread)
                XCTAssertTrue(until { message == words(for: thread) }, message)
            }

            send.tap()
            XCTAssertTrue(until(within: 10) { message == "" }, "It stays")
            expect(
                conversation.staticTexts[words(for: .checkout)].firstMatch,
                "It isn't in the thread that was in front")
            open(.toggle)
            XCTAssertTrue(until { message == words(for: .toggle) }, "Its draft is gone: \(message)")
        }

        func testChangesTheThreadWhileWriting() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "The list hides the box.")
            try begin()
            listed(DemoThread.toggle.title).tap()
            expect(messageBox, "The message box doesn't show up")
            messageBox.rest()
            let end = messageBox.frame.maxY
            for next in [DemoThread.checkout, .toggle, .checkout, .toggle] {
                startWriting()
                // The list goes to its selection as the keyboard comes.
                isListAtTop = false
                listed(next.title).tap()
                XCTAssertTrue(
                    until { threadActions.exists && threadActions.label == next.title },
                    "“\(next.title)” doesn't open")
                XCTAssertTrue(
                    until { messageBox.exists && abs(messageBox.frame.maxY - end) < 4 },
                    "The box isn't back at the end of the page")
            }
            startWriting()
        }
    #endif

    /// What's above the box is the thread's own, also of one chosen from the list
    /// beside another.
    func testShowsWhatWaitsInTheNextThread() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .phone, "The list hides the box.")
        try begin()
        listed(DemoThread.search.title).tap()
        expect(messageBox, "The message box doesn't show up")
        for (thread, name) in [(DemoThread.toggle, "next"), (.checkout, "later")] {
            try change(thread, to: Pending(queue: [name], isBusy: true))
            listed(thread.title).tap()
            XCTAssertTrue(
                until { messageBox.exists && messageBox.label.contains(thread.title) },
                "“\(thread.title)” doesn't open")
            expect(pill("queue"), "Nothing says what waits in “\(thread.title)”", within: 8)
            isListAtTop = false
        }
        startWriting()
        expect(pill("queue"), "It goes as one writes", within: 5)
        app.typeText("Use the smaller index")
        let send = app.buttons["send-message"].firstMatch
        XCTAssertTrue(until { ["Queue", "Steer now"].contains(send.label) }, "It says \(send.label)")
        if send.label == "Queue" {
            send.tap()
        } else {
            send.press(forDuration: 1)
            expect(menuItem("Queue"), "It can't wait", within: 5)
            menuItem("Queue").tap()
        }
        XCTAssertTrue(
            until(within: 8) { pill("queue").exists && pill("queue").label.contains("2") },
            "The next one isn't there")
    }

    func testTakesASuggestion() throws {
        try begin(in: .search)
        expect(messageBox, "The message box doesn't show up")
        startWriting()
        let suggested = app.scrollViews["suggestions"].buttons
        messageBox.typeText("@dark")
        let thread = suggested.matching(
            NSPredicate(format: "label BEGINSWITH 'Add a dark mode toggle'")
        ).firstMatch
        expect(thread, "No thread is suggested")
        thread.tap()
        XCTAssertTrue(until { !message.contains("@dark") }, "It isn't taken")

        messageBox.typeText("/recipe-3")
        let command = suggested.matching(
            NSPredicate(format: "label BEGINSWITH '/recipe-30'")
        ).firstMatch
        expect(command, "No command is suggested", within: 5)
        command.tap()
        XCTAssertTrue(command.goes(), "The list stays")

        app.buttons["send-message"].firstMatch.tap()
        XCTAssertTrue(until(within: 10) { message.isEmpty }, "It stays")
        let sent = try sentToServer()
        XCTAssertTrue(sent.contains(DemoThread.toggle.id) && sent.contains("/recipe-30"), sent)
    }
}
