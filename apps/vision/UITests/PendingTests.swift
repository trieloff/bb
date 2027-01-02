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
        // The keyboard goes along with it.
        choice("In the settings").rest()
        choice("In the settings").tap()
        expect(choice("Allow once"), "The next request doesn't show up")
        // It comes up as high as it needs to be, and what's in it moves until then.
        choice("Allow once").rest()
        choice("Allow once").tap()
        expect(messageBox, "The message box doesn't come back")
        XCTAssertEqual(messageBox.value as? String, "Half a thought")
        let heard = try heard()
        XCTAssertTrue(heard.contains(#""selected":["In the settings"]"#), heard)
        XCTAssertTrue(heard.contains("allow_once"), heard)
        startWriting()
    }

    func testAddsSecretsAndLeavesOtherFormsToThePage() throws {
        try begin(in: .toggle, waitingWith: Pending(asks: ["secrets"]))
        expect(choice("Enter it"), "The request for secrets doesn't show up")
        XCTAssertTrue(messageBox.goes(), "The message box stays")
        choice("Enter it").tap()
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
        expect(choice("Skip"), "The next request doesn't show up")
        choice("Skip").rest()
        choice("Skip").tap()
        expect(messageBox, "The message box doesn't come back")
        heard = try self.heard()
        XCTAssertTrue(heard.contains(#""cancel""#), heard)

        try change(.toggle, to: Pending(asks: ["codex"]))
        expect(choice("It stays dark"), "What Codex asks doesn't show up")
        choice("It stays dark").rest()
        choice("It stays dark").tap()
        expect(messageBox, "The message box doesn't come back")
        heard = try self.heard()
        XCTAssertTrue(
            heard.contains(#"{"respond":{"value":{"answers":{"question-1":{"selected":["option-2"]}}}}}"#), heard)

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
        XCTAssertTrue(pill("queue").goes(), "The sign stays without a message")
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

        // The signs keep up with the thread.
        try change(.search, to: Pending(work: ["command"]))
        XCTAssertTrue(pill("agents").goes(within: 10), "The agent stays")
        XCTAssertTrue(todos.goes(), "The to-do list stays")
        openPill("jobs", with: "Stop Serve the preview")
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
        choose("Permissions", saying: "Edits", "Full Access")
        choose("Model", saying: "GPT-5.6-Sol", "GPT-5.6-Luna")
        openMenu()
        XCTAssertTrue(setting("Permissions").label.contains("Full"), setting("Permissions").label)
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
            let files = app.buttons["Files"].firstMatch
            expect(files, "The menu doesn't open", within: 5)
            // Beside the menu.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.3)).tap()
            XCTAssertTrue(files.goes(), "The menu stays")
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

    /// That it sleeps is said in the box, and ends from there, or from its menu in the list.
    func testWakesAThreadInItsBox() throws {
        try begin(undoTime: 1, having: .calm)
        choose("Snooze", for: DemoThread.checkout.title)
        try change(.checkout, to: Pending(work: ["agents"]))
        choose(scope: "Snoozed")
        choose("Wake now", for: "Try the new checkout")
        XCTAssertTrue(thread("Try the new checkout").goes(), "It's still among the snoozed ones")
        thread(DemoThread.checkout.title).tap()
        expect(pill("agents"), "Nothing says who works", within: 10)
        let sleep = app.otherElements["strip-snoozed"].firstMatch
        expect(sleep, "Nothing says that it sleeps")
        expectOneBox(with: sleep, pill("agents"))
        sleep.buttons["Wake"].firstMatch.tap()
        XCTAssertTrue(sleep.goes(), "It sleeps on")
        XCTAssertTrue(pill("agents").exists, "The others go as well")
    }

    /// Whatever goes on around a thread, nothing but the message box floats at its end.
    func testSaysAllOfItInTheBox() throws {
        try begin(in: .toggle, waitingWith: Pending(queue: ["later"], work: ["command", "agents"]))
        let question = app.otherElements["thread-strip"].firstMatch
        let signs = ["queue", "jobs", "agents"].map(pill)
        expect(question, "The thread doesn't say what it waits for")
        expect(signs[2], "Nothing says who works", within: 10)
        expectOneBox(with: [question] + signs + [messageBox])

        startWriting()
        if app.keyboards.firstMatch.waitForExistence(timeout: 2),
            UIDevice.current.userInterfaceIdiom == .phone
        {
            XCTAssertTrue(question.goes(), "It takes the room of the conversation")
            expectOneBox(with: signs)
            app.typeText("Half a thought")
            XCTAssertTrue(signs[2].goes(), "It takes the room of the words")
        }

        try ask("archive/\(DemoThread.toggle.id)", Data())
        let archived = app.otherElements["notice"].firstMatch
        expect(archived, "Nothing says that it's archived")
        XCTAssertTrue(messageBox.goes(), "There's still something to write in")
        expectOneBox(with: archived)
    }

    private func expectOneBox(with parts: XCUIElement...) { expectOneBox(with: parts) }

    private func expectOneBox(with parts: [XCUIElement]) {
        let boxes = app.otherElements.matching(identifier: "box")
        boxes.firstMatch.rest()
        XCTAssertEqual(boxes.count, 1, "There's more than one box")
        let box = boxes.firstMatch.frame.insetBy(dx: -1, dy: -1)
        for part in parts {
            XCTAssertTrue(part.exists && box.contains(part.frame), "Not in the box: \(part)")
        }
    }

    /// What waits to be sent, in the conversation.
    private var pile: XCUIElement { app.buttons["waiting"].firstMatch }

    /// One of the signs in the message box.
    private func pill(_ name: String) -> XCUIElement {
        app.descendants(matching: .any)["pill-\(name)"].firstMatch
    }

    private func openPill(_ name: String, with button: String = "Close") {
        expect(pill(name), "There's no sign for it")
        // It says more once others go, and takes no taps while it changes.
        pill(name).rest()
        pill(name).tap()
        expect(app.buttons[button].firstMatch, "It doesn't open", within: 5)
    }

    private func openMenu() {
        let add = app.buttons["composer-add"].firstMatch
        XCTAssertTrue(until { add.isHittable }, "Something lies over the box")
        add.tap()
        expect(menuItem("Files"), "The menu doesn't open", within: 5)
        menuItem("Files").rest()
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
        // The row scrolls, with this one at its end.
        func bring(_ chip: XCUIElement) {
            let window = app.windows.firstMatch.frame
            func isSeen(_ one: XCUIElement) -> Bool { window.contains(one.frame) }
            for _ in 0..<8 where !isSeen(chip) {
                guard let seen = projects.allElementsBoundByIndex.last(where: isSeen) else { return }
                if chip.frame.midX > seen.frame.midX { seen.swipeLeft() } else { seen.swipeRight() }
            }
        }
        let none = projects["No project"].firstMatch
        bring(none)
        none.tap()
        XCTAssertTrue(until { none.isSelected }, "It isn't chosen")
        let demo = projects["demo-app"].firstMatch
        bring(demo)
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
        XCTAssertTrue(until { branch.exists && branch.value as? String == "release/7.2" }, "It isn't chosen")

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
        /// The box stays as the thread below it changes, and what's written in it goes
        /// to the one that's there now. As the keyboard goes, the box is back at the end.
        func testWritesToTheThreadInFront() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "The list hides the box.")
            try begin()
            let send = app.buttons["send-message"].firstMatch
            var end: CGFloat?
            func open(_ thread: DemoThread) {
                listed(thread.title).tap()
                // The list goes to its selection as the keyboard comes.
                isListAtTop = false
                XCTAssertTrue(
                    until { messageBox.exists && messageBox.label.contains(thread.title) },
                    "“\(thread.title)” doesn't open")
                if end == nil { messageBox.rest() }
                let place = end ?? messageBox.frame.maxY
                end = place
                XCTAssertTrue(
                    until { messageBox.exists && abs(messageBox.frame.maxY - place) < 4 },
                    "The box isn't back at the end of the page")
            }
            func words(for thread: DemoThread) -> String { "For \(thread.title)" }
            for thread in [DemoThread.toggle, .checkout] {
                open(thread)
                XCTAssertEqual(message, "", "It has the words of the one before")
                startWriting()
                app.typeText(words(for: thread))
                XCTAssertTrue(
                    until { send.isEnabled }, "“\(message)” can't be sent to “\(thread.title)”")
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
        waitForKeyboardToSettle()
        thread.rest()
        thread.tap()
        XCTAssertTrue(until { !message.contains("@dark") }, "It isn't taken")
        let height = messageBox.frame.height
        // The space after it, and then all of its name at once.
        messageBox.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2))
        XCTAssertTrue(until { message.isEmpty }, "It isn't one thing to delete: \(message)")
        XCTAssertEqual(messageBox.frame.height, height, accuracy: 1, "It makes the box higher")
        messageBox.typeText("@dark")
        expect(thread, "It isn't suggested again")
        waitForKeyboardToSettle()
        thread.rest()
        thread.tap()
        XCTAssertTrue(until { !message.contains("@dark") }, "It isn't taken again")

        messageBox.typeText("/recipe-3")
        let command = suggested.matching(
            NSPredicate(format: "label BEGINSWITH '/recipe-30'")
        ).firstMatch
        expect(command, "No command is suggested", within: 5)
        waitForKeyboardToSettle()
        command.rest()
        command.tap()
        XCTAssertTrue(command.goes(), "The list stays")

        app.buttons["send-message"].firstMatch.tap()
        XCTAssertTrue(until(within: 10) { message.isEmpty }, "It stays")
        let sent = try sentToServer()
        XCTAssertTrue(sent.contains(DemoThread.toggle.id) && sent.contains("/recipe-30"), sent)
    }
}
