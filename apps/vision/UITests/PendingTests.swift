import XCTest

/// Answers agents and changes the queue, which the stand-in server has only
/// once a test asks for them.
extension SmokeTests {
    /// Has the thread wait for these, by the names stand-in-pending.mjs gives them.
    private func wait(
        _ threadID: String, asks: [String] = [], queue: [String] = [], work: [String] = []
    ) async throws {
        let place = try address("BB_SERVER") + "/stand-in/pending/\(threadID)"
        var request = URLRequest(url: try XCTUnwrap(URL(string: place)))
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(["asks": asks, "queue": queue, "work": work])
        _ = try await URLSession.shared.data(for: request)
    }

    /// The bodies of the requests the server got about them, as text.
    func heard() async throws -> String {
        let url = try XCTUnwrap(URL(string: try address("BB_SERVER") + "/stand-in/heard"))
        return String(decoding: try await URLSession.shared.data(from: url).0, as: UTF8.self)
    }

    private var ask: XCUIElement { app.otherElements["ask"].firstMatch }
    private func choice(_ title: String) -> XCUIElement { app.buttons[title].firstMatch }

    func testAnswersAnAgent() async throws {
        let id = "thr_demo00000001"
        try await wait(id)
        try launchConnected()
        listed("Add a dark mode toggle").tap()
        startWriting()
        app.typeText("Half a thought")
        try await wait(id, asks: ["question", "approval"])
        expect(choice("In the settings"), "The question doesn't show up")
        XCTAssertTrue(messageBox.waitForNonExistence(timeout: 5), "The message box stays")
        choice("In the settings").tap()
        expect(choice("Allow once"), "The next request doesn't show up")
        choice("Allow once").tap()
        expect(messageBox, "The message box doesn't come back")
        XCTAssertEqual(messageBox.value as? String, "Half a thought")
        let heard = try await heard()
        XCTAssertTrue(heard.contains(#""selected":["In the settings"]"#), heard)
        XCTAssertTrue(heard.contains("allow_once"), heard)
        startWriting()
    }

    func testAnswersSeveralQuestionsAtOnce() async throws {
        let id = "thr_demo00000001"
        try await wait(id, asks: ["questions"])
        try launchConnected()
        listed("Add a dark mode toggle").tap()
        expect(choice("Home"), "The questions don't show up")
        let send = choice("Send answers")
        XCTAssertFalse(send.isEnabled)
        choice("In the header").tap()
        choice("Home").tap()
        choice("Help").tap()
        XCTAssertTrue(send.isEnabled, "The optional question holds the answers up")
        send.tap()
        expect(messageBox, "The message box doesn't come back")
        let heard = try await heard()
        XCTAssertTrue(heard.contains(#""selected":["Home","Help"]"#), heard)
    }

    func testAddsSecretsAndLeavesOtherFormsToThePage() async throws {
        let id = "thr_demo00000001"
        try await wait(id, asks: ["secrets"])
        try launchConnected()
        listed("Add a dark mode toggle").tap()
        expect(choice("Enter…"), "The request for secrets doesn't show up")
        XCTAssertFalse(messageBox.exists, "The message box stays")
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
        var heard = try await heard()
        XCTAssertTrue(heard.contains(answer), heard)

        try await wait(id, asks: ["secrets"])
        expect(choice("Decline"), "The next request doesn't show up")
        choice("Decline").tap()
        expect(messageBox, "The message box doesn't come back")
        heard = try await self.heard()
        XCTAssertTrue(heard.contains(#""cancel""#), heard)

        try await wait(id, asks: ["form"])
        XCTAssertTrue(messageBox.waitForNonExistence(timeout: 8), "The box covers the page's form")
        XCTAssertFalse(ask.exists)
    }

    func testChangesTheQueue() async throws {
        let id = "thr_demo00000002"
        try await wait(id, queue: ["next", "later"])
        try launchConnected()
        listed("Fix the flaky checkout test").tap()
        let queued = app.buttons.matching(identifier: "Queued message")
        expect(conversation.staticTexts["Then check the contrast of the links"].firstMatch, "There's no queue")
        XCTAssertEqual(queued.count, 2)

        queued.firstMatch.tap()
        expect(menuItem("Edit…"), "The queued message has no menu", within: 5)
        chooseMenuItem("Edit…")
        let editor = app.textViews["queued-text"].firstMatch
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
        XCTAssertTrue(edited.waitForNonExistence(timeout: 5), "It wasn't deleted")
        XCTAssertEqual(queued.count, 1)
        try await wait(id)
    }

    func testLooksIntoTheWork() async throws {
        let id = "thr_demo00000003"
        try await wait(id, work: ["todos", "workflow", "command"])
        try launchConnected()
        listed("Speed up the search index").tap()
        let todos = app.buttons["work-todos"].firstMatch
        expect(todos, "The to-do list doesn't show up")
        XCTAssertEqual(todos.value as? String, "1/4 complete")
        todos.tap()
        expect(app.staticTexts["Add the dark set"].firstMatch, "The to-do list doesn't open", within: 5)
        app.buttons["Close"].firstMatch.tap()

        // The line keeps up with the thread.
        try await wait(id, work: ["command"])
        XCTAssertTrue(todos.waitForNonExistence(timeout: 10), "The to-do list stays")
        let command = app.buttons["work-background"].firstMatch
        command.tap()
        let stop = app.buttons["Stop Serve the preview"].firstMatch
        expect(stop, "The command can't be stopped", within: 5)
        stop.tap()
        XCTAssertTrue(command.waitForNonExistence(timeout: 10), "The command isn't gone")
        XCTAssertFalse(stop.exists, "What tells of it stays")
        let heard = try await heard()
        XCTAssertTrue(heard.contains(#""stop":"item_preview""#), heard)
        try await wait(id)
    }

    /// The line under the message box.
    func testChangesWhatTheAgentMayDo() throws {
        try launchConnected()
        listed("Speed up the search index").tap()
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
        let isFull = expectation(
            for: NSPredicate(format: "value BEGINSWITH 'Full'"), evaluatedWith: mode)
        wait(for: [isFull], timeout: 5)

        app.buttons["context-window"].firstMatch.tap()
        let used = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "5\\s?% used")
        ).firstMatch
        expect(used, "The context doesn't open", within: 5)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(used.waitForNonExistence(timeout: 5), "It stays open")
    }

    func testPicksAProject() throws {
        try launchConnected()
        app.buttons["New thread"].firstMatch.tap()
        let project = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Project'")
        ).firstMatch
        expect(project, "The line under the box doesn't show up")
        project.tap()
        let choice = app.buttons["demo-app"].firstMatch
        expect(app.staticTexts["Project"].firstMatch, "The projects don't show up", within: 5)
        choice.tap()
        let isChosen = expectation(
            for: NSPredicate(format: "value CONTAINS 'demo-app'"), evaluatedWith: project)
        wait(for: [isChosen], timeout: 5)
    }

    func testPicksAModel() throws {
        try launchConnected()
        listed("Speed up the search index").tap()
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
        sleep(1)
        app.buttons["previous-choices"].firstMatch.tap()
        choose("GPT-5.6-Luna")
        // The box says so too, but not to a test while this is open.
        let isChosen = expectation(
            for: NSPredicate(format: "isSelected == true"),
            evaluatedWith: app.buttons["GPT-5.6-Luna"].firstMatch)
        wait(for: [isChosen], timeout: 5)

        choose("Hand off to new thread")
        expect(app.staticTexts["Handoff to new thread"].firstMatch, "It doesn't start", within: 5)
    }

    func testTakesASuggestion() throws {
        try launchConnected()
        listed("Speed up the search index").tap()
        expect(messageBox, "The message box doesn't show up")
        startWriting()
        let suggested = app.scrollViews["suggestions"].buttons
        messageBox.typeText("@dark")
        let thread = suggested.matching(
            NSPredicate(format: "label BEGINSWITH 'Add a dark mode toggle'")
        ).firstMatch
        expect(thread, "No thread is suggested")
        thread.tap()
        let isTaken = expectation(
            for: NSPredicate(format: "NOT value CONTAINS '@dark'"), evaluatedWith: messageBox)
        wait(for: [isTaken], timeout: 5)

        messageBox.typeText("/recipe-3")
        let command = suggested.matching(
            NSPredicate(format: "label BEGINSWITH 'recipe-30'")
        ).firstMatch
        expect(command, "No command is suggested", within: 5)
        command.tap()
        XCTAssertTrue(command.waitForNonExistence(timeout: 5), "The list stays")
    }
}
