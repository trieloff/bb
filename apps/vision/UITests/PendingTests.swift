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

    /// In the menu that adds things.
    func testChangesWhatTheAgentMayDo() throws {
        try begin(in: .search)
        startWriting()
        openSetting("Permission mode", saying: "Edits")
        choose("Full Access")
        XCTAssertTrue(row("Full Access").goes(), "The choices stay")
        openSetting("Permission mode", saying: "Full")
        leaveChoices()

        openSetting("Memory", saying: "5")
        let full = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "5\\s?% full")
        ).firstMatch
        expect(full, "The memory doesn't open", within: 5)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(full.goes(), "It stays open")
    }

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
        XCTAssertTrue(try until { try heard().contains(sent) }, "It went out another way")
    }

    #if os(iOS)
        /// Whatever opens from the box, whoever is writing goes on after it.
        func testKeepsTheKeyboard() throws {
            try begin(in: .search, waitingWith: Pending(isBusy: true))
            startWriting()
            app.typeText("Use the smaller index")
            let keyboard = app.keyboards.firstMatch
            expect(keyboard, "There's no keyboard", within: 5)

            openSetting("Model")
            leaveChoices()
            expect(keyboard, "It's gone after the settings", within: 5)

            openSetting("Memory")
            expect(app.buttons["Close"].firstMatch, "The memory doesn't open", within: 5)
            app.buttons["Close"].firstMatch.tap()
            expect(keyboard, "It's gone after the memory", within: 5)

            app.buttons["composer-add"].firstMatch.tap()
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

    /// One of those above the message box.
    private func pill(_ name: String) -> XCUIElement {
        app.descendants(matching: .any)["pill-\(name)"].firstMatch
    }

    private func openPill(_ name: String) {
        expect(pill(name), "There's no pill for it")
        pill(name).tap()
        expect(app.buttons["Close"].firstMatch, "It doesn't open", within: 5)
    }

    private func row(_ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    /// In the panel for the agent's settings.
    private func choose(_ start: String) {
        expect(row(start), "There is no \(start)", within: 5)
        // Sliding in, it doesn't take a tap yet.
        row(start).rest()
        row(start).tap()
    }

    private func leaveChoices() {
        let close = app.buttons["leave-choices"].firstMatch
        expect(close, "The choices don't show up", within: 5)
        close.rest()
        close.tap()
        XCTAssertTrue(close.goes(), "The choices stay")
    }

    /// In the menu of the plus button, which says what is chosen.
    private func openSetting(_ name: String, saying choice: String = "") {
        let add = app.buttons["composer-add"].firstMatch
        XCTAssertTrue(until { add.isHittable }, "Something lies over the box")
        add.tap()
        let item = app.collectionViews.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", name)
        ).firstMatch
        expect(item, "The menu has no “\(name)”", within: 5)
        XCTAssertTrue(choice.isEmpty || item.label.contains(choice), item.label)
        item.rest()
        item.tap()
    }

    func testPicksAProject() throws {
        try begin(inACrowd: true)
        app.buttons["New thread"].firstMatch.tap()
        let projects = app.buttons.matching(identifier: "project")
        expect(projects.firstMatch, "The projects don't show up")
        let none = projects["No project"].firstMatch
        XCTAssertTrue(until { none.isSelected }, "It begins with a project")
        XCTAssertGreaterThan(projects.count, 4)
        let demo = projects["demo-app"].firstMatch
        demo.tap()
        expect(app.buttons["Environment"].firstMatch, "The page doesn't know of it", within: 5)
        XCTAssertTrue(demo.isSelected && !none.isSelected)

        // Left without a choice, the page's own list goes as well.
        app.buttons["All projects"].firstMatch.tap()
        let add = app.buttons["New project"].firstMatch
        expect(add, "The list doesn't open", within: 5)
        app.buttons["leave-choices"].firstMatch.tap()
        XCTAssertTrue(add.goes(), "The list stays open")
        let theirs = app.webViews.descendants(matching: .any)["New project"].firstMatch
        XCTAssertTrue(theirs.goes(), "The page still shows its list")
        XCTAssertTrue(demo.isSelected)

        startWriting()
        XCTAssertGreaterThan(
            messageBox.frame.minY, demo.frame.maxY, "The box isn't below the projects")
    }

    func testPicksAModel() throws {
        try begin(in: .search)
        startWriting()
        openSetting("Model")
        choose("Reasoning")
        expect(app.staticTexts["Reasoning"].firstMatch, "The levels don't show up", within: 5)
        choose("Low")
        choose("Reasoning, Low")
        app.buttons["previous-choices"].firstMatch.rest()
        app.buttons["previous-choices"].firstMatch.tap()
        choose("GPT-5.6-Luna")
        // The box says so too, but not to a test while this is open.
        XCTAssertTrue(
            until { app.buttons["GPT-5.6-Luna"].firstMatch.isSelected }, "It isn't chosen")

        choose("Hand off to new thread")
        expect(app.staticTexts["Handoff to new thread"].firstMatch, "It doesn't start", within: 5)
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
            app.buttons["Hide Sidebar"].firstMatch.tap()
            startWriting()
        }
    #endif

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
        XCTAssertTrue(
            until { (messageBox.value as? String)?.contains("@dark") == false }, "It isn't taken")

        messageBox.typeText("/recipe-3")
        let command = suggested.matching(
            NSPredicate(format: "label BEGINSWITH 'recipe-30'")
        ).firstMatch
        expect(command, "No command is suggested", within: 5)
        command.tap()
        XCTAssertTrue(command.goes(), "The list stays")
    }
}
