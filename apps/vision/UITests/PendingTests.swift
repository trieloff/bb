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

    /// The line under the message box.
    func testChangesWhatTheAgentMayDo() throws {
        try begin(in: .search)
        expect(messageBox, "The message box doesn't show up")
        #if os(iOS)
            // A narrow page only has the line while someone writes.
            startWriting()
        #endif
        let mode = app.buttons["Permission mode"].firstMatch
        expect(mode, "The line under the box doesn't show up", within: 5)
        XCTAssertTrue((mode.value as? String)?.hasSuffix("Edits") == true, "\(mode.value ?? "")")
        mode.tap()
        let full = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Full Access'")
        ).firstMatch
        expect(full, "The modes don't show up", within: 5)
        full.tap()
        XCTAssertTrue(
            until { (mode.value as? String)?.hasPrefix("Full") == true }, "\(mode.value ?? "")")

        app.buttons["context-window"].firstMatch.tap()
        let used = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "5\\s?% used")
        ).firstMatch
        expect(used, "The context doesn't open", within: 5)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(used.goes(), "It stays open")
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
        expect(messageBox, "The message box doesn't show up")
        #if os(iOS)
            startWriting()
        #endif
        let model = app.buttons["Provider, model and reasoning"].firstMatch
        expect(model, "The box doesn't name the model", within: 5)
        model.tap()
        func choose(_ start: String) {
            let choice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start))
                .firstMatch
            expect(choice, "There is no \(start)", within: 5)
            choice.tap()
        }
        choose("Reasoning")
        expect(app.staticTexts["Reasoning"].firstMatch, "The levels don't show up", within: 5)
        choose("Low")
        choose("Reasoning, Low")
        // Sliding in, it doesn't take a tap yet.
        app.buttons["previous-choices"].firstMatch.rest()
        app.buttons["previous-choices"].firstMatch.tap()
        choose("GPT-5.6-Luna")
        // The box says so too, but not to a test while this is open.
        XCTAssertTrue(
            until { app.buttons["GPT-5.6-Luna"].firstMatch.isSelected }, "It isn't chosen")

        choose("Hand off to new thread")
        expect(app.staticTexts["Handoff to new thread"].firstMatch, "It doesn't start", within: 5)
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
