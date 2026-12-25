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
        let queued = app.buttons.matching(identifier: "Queued message")
        expect(conversation.staticTexts["Then check the contrast of the links"].firstMatch, "There's no queue")
        XCTAssertEqual(queued.count, 2)

        queued.firstMatch.tap()
        expect(menuItem("Edit…"), "The queued message has no menu", within: 5)
        chooseMenuItem("Edit…")
        let editor = app.textViews["edited-text"].firstMatch
        expect(editor, "The message can't be edited", within: 5)
        editor.tap()
        app.typeText(" too")
        app.buttons["Save"].firstMatch.tap()
        let edited = conversation.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", " too")
        ).firstMatch
        expect(edited, "The edit isn't there")

        queued.firstMatch.tap()
        expect(menuItem("Delete"), "The queued message has no menu", within: 5)
        chooseMenuItem("Delete")
        XCTAssertTrue(edited.goes(), "It wasn't deleted")
        XCTAssertEqual(queued.count, 1)
    }

    func testSendsWaitingMessagesTogether() throws {
        try begin(in: .checkout, waitingWith: Pending(queue: ["next", "later"]))
        let queued = app.buttons.matching(identifier: "Queued message")
        expect(queued.element(boundBy: 1), "There's no queue")
        queued.element(boundBy: 1).tap()
        expect(menuItem("Send together with those above"), "It can't go with the other", within: 5)
        chooseMenuItem("Send together with those above")
        XCTAssertTrue(
            until { (try? heard().contains("groupBoundaryQueuedMessageId")) == true },
            "The server wasn't asked")
    }

    func testLooksIntoTheWork() throws {
        try begin(in: .search, waitingWith: Pending(work: ["todos", "workflow", "command"]))
        let work = app.buttons["work"].firstMatch
        expect(work, "Nothing tells what goes on")
        XCTAssertTrue(work.label.contains("To-do 1 of 4"), work.label)
        work.tap()
        expect(app.staticTexts["Add the dark set"].firstMatch, "The to-do list doesn't open", within: 5)
        app.buttons["Close"].firstMatch.tap()

        // The line keeps up with the thread.
        try change(.search, to: Pending(work: ["command"]))
        XCTAssertTrue(
            until(within: 10) { !work.label.contains("To-do") }, "The to-do list stays")
        work.tap()
        let stop = app.buttons["Stop Serve the preview"].firstMatch
        expect(stop, "The command can't be stopped", within: 5)
        stop.tap()
        XCTAssertTrue(work.goes(within: 10), "The command isn't gone")
        XCTAssertTrue(stop.goes(), "What tells of it stays")
        let heard = try heard()
        XCTAssertTrue(heard.contains(#""stop":"item_preview""#), heard)
    }

    /// Behind the name of the model.
    func testChangesWhatTheAgentMayDo() throws {
        try begin(in: .search)
        startWriting()
        let model = app.buttons["model"].firstMatch
        expect(model, "The box doesn't name the model", within: 5)
        XCTAssertTrue((model.value as? String)?.contains("Edits") == true, "\(model.value ?? "")")
        model.tap()
        choose("Permission mode")
        choose("Full Access")
        XCTAssertTrue(
            until { row("Permission mode").label.contains("Full") }, row("Permission mode").label)
        leavePanel()
        startWriting()
        XCTAssertTrue(
            until { (model.value as? String)?.contains("Full") == true }, "\(model.value ?? "")")

        app.buttons["context-window"].firstMatch.tap()
        let full = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "5\\s?% full")
        ).firstMatch
        expect(full, "The memory doesn't open", within: 5)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(full.goes(), "It stays open")
    }

    /// While the agent works, the button that sends says how.
    func testSaysHowAMessageGoesOut() throws {
        try begin(in: .search, waitingWith: Pending(isBusy: true))
        startWriting()
        let mode = app.buttons["send-mode"].firstMatch
        XCTAssertFalse(mode.exists, "There's nothing to send yet")
        app.typeText("Use the smaller index")
        expect(mode, "The button doesn't say how it sends", within: 5)
        let usual = try XCTUnwrap(mode.value as? String)
        let other = usual == "Steer" ? "Queue" : "Steer"
        mode.tap()
        // Each comes with a line that explains it.
        let way = app.collectionViews.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", other)
        ).firstMatch
        expect(way, "The other way isn't offered", within: 5)
        way.tap()
        XCTAssertTrue(until { mode.value as? String == other }, "It stays \(mode.value ?? "")")
        app.buttons["send-message"].firstMatch.tap()
        XCTAssertTrue(until(within: 10) { messageBox.value as? String == "" }, "It stays")
        let sent = #""sent":"Use the smaller index","mode":"\#(other.lowercased())-if-active""#
        XCTAssertTrue(try until { try heard().contains(sent) }, "It went out another way")

        // Only for the one message.
        startWriting()
        app.typeText("And test it")
        expect(mode, "The button doesn't say how it sends", within: 5)
        XCTAssertEqual(mode.value as? String, usual)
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

    private func leavePanel() {
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(row("Permission mode").goes(), "The panel stays open")
    }

    func testPicksAProject() throws {
        try begin()
        app.buttons["New thread"].firstMatch.tap()
        let project = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Project'")
        ).firstMatch
        expect(project, "The line under the box doesn't show up")
        project.tap()
        let choice = app.buttons["demo-app"].firstMatch
        expect(app.staticTexts["Project"].firstMatch, "The projects don't show up", within: 5)
        choice.tap()
        XCTAssertTrue(
            until { (project.value as? String)?.contains("demo-app") == true },
            "\(project.value ?? "")")
    }

    func testPicksAModel() throws {
        try begin(in: .search)
        startWriting()
        let model = app.buttons["model"].firstMatch
        expect(model, "The box doesn't name the model", within: 5)
        model.tap()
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
