import XCTest

/// The app for someone who can't see the screen: the system's own audit of the main screens,
/// and what VoiceOver goes through in a thread.
extension SmokeTests {
    // MARK: - The audit

    /// Has the system look at what's on the screen now, and says all it finds at once.
    private func audit(
        _ screen: String, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        var findings: [String] = []
        try app.performAccessibilityAudit(for: .all) { issue in
            let element = try? issue.element?.snapshot()
            let place = element.map { "\($0.frame.integral)" } ?? "nowhere"
            findings.append(
                "\(issue.compactDescription) [\(issue.auditType.rawValue)]: “\(element?.label ?? "")” "
                    + "\(element?.identifier ?? "") type \(element?.elementType.rawValue ?? 0) \(place)")
            return true
        }
        XCTAssertTrue(
            findings.isEmpty, "\(screen):\n" + findings.sorted().joined(separator: "\n"), file: file, line: line)
    }

    func testAuditsTheInbox() throws {
        try begin(at: "Inbox", having: .queue)
        expect(app.descendants(matching: .any)["card"].firstMatch, "Nothing waits")
        try audit("The Inbox with a card")
    }

    func testAuditsTheEmptyInbox() throws {
        try begin(at: "Inbox", having: .calm)
        expect(app.descendants(matching: .any)["up-next-automation"].firstMatch, "Nothing comes")
        try audit("The Inbox when nothing waits")
    }

    func testAuditsWork() throws {
        try begin(at: "Work", inACrowd: true)
        expect(thread("Weekly numbers"), "There's no work")
        try audit("Work")
    }

    func testAuditsProjects() throws {
        try begin(at: "Projects", inACrowd: true, pinning: ["thr_coord_harbor", "thr_coord_cedar"])
        expect(threads.buttons["pinned"].firstMatch, "There are no cards")
        try audit("Projects")
    }

    func testAuditsSearch() throws {
        try begin()
        expect(threads.cells.firstMatch, "The native list didn't load")
        try audit("Search")
    }

    func testAuditsAThread() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["pictures", "links", "table-load", "report", "steps"]))
        expect(conversation, "The app doesn't show the messages")
        expect(conversation.descendants(matching: .any)["run"].firstMatch, "Nothing was done")
        try audit("A thread")
    }

    func testAuditsTheDetails() throws {
        try begin(in: .toggle)
        openDetails()
        try audit("A thread's details")
    }

    func testAuditsAPicture() throws {
        try begin(in: .toggle, waitingWith: Pending(rows: ["pictures"]))
        let picture = conversation.buttons["picture"].firstMatch
        expect(picture, "There are no pictures")
        XCTAssertTrue(until { picture.isEnabled }, "It doesn't load")
        picture.rest()
        picture.tap()
        expect(app.descendants(matching: .any)["large-picture"].firstMatch, "It doesn't open")
        try audit("The picture viewer")
    }

    #if os(iOS)
        func testAuditsThePalette() throws {
            try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "A phone has the search instead.")
            try begin(in: .toggle)
            expect(messageBox, "The thread didn't open")
            app.typeKey("k", modifierFlags: .command)
            expect(app.textFields["palette-field"].firstMatch, "⌘K doesn't open the palette")
            try audit("The palette")
        }
    #endif

    // MARK: - With VoiceOver

    private var stops: [XCUIElement] {
        conversation.descendants(matching: .any).matching(identifier: "one-stop").allElementsBoundByIndex
    }

    /// Galleries, steps, links and tables are one thing each, and what the person wrote is a
    /// heading that says so.
    func testGoesThroughAThreadWithVoiceOver() throws {
        try begin(
            in: .toggle, waitingWith: Pending(rows: ["pictures", "links", "table-load", "steps"]),
            looking: ["voice"])
        let turn = conversation.descendants(matching: .any)["turn"].firstMatch
        expect(turn, "What the person wrote is no heading")
        XCTAssertEqual(turn.label, "You: Add a dark mode toggle to the settings screen.")
        XCTAssertFalse(
            conversation.staticTexts["Add a dark mode toggle to the settings screen."].firstMatch.exists,
            "It's there twice")
        for group in ["pictures", "links", "table", "run"] {
            let whole = conversation.descendants(matching: .any).matching(identifier: group).firstMatch
            expect(whole, "There's no \(group)")
            let parts = whole.descendants(matching: .any).matching(
                NSPredicate(format: "label != '' OR identifier == 'one-stop'"))
            XCTAssertTrue(until { parts.count == 1 }, "\(group) has \(parts.count) stops")
            XCTAssertFalse(parts.firstMatch.label.isEmpty, "\(group) doesn't say what it is")
        }
        let table = conversation.descendants(matching: .any).matching(identifier: "table").firstMatch
            .descendants(matching: .any)["one-stop"].firstMatch
        XCTAssertTrue(table.label.contains(", ") && table.label.contains("; "), table.label)
        XCTAssertTrue((table.value as? String)?.hasPrefix("1 of ") == true, "\(table.value ?? "")")
    }

    /// A card that was moved is where VoiceOver has it, and says so.
    func testKeepsAMovedCardInItsPlace() throws {
        try begin(at: "Projects", inACrowd: true, pinning: ["thr_coord_harbor", "thr_coord_cedar", "thr_coord_moss"])
        func card(_ name: String) -> XCUIElement {
            threads.buttons.matching(identifier: "pinned")["\(name) Coordinator"].firstMatch
        }
        func says(_ place: String, _ name: String) -> Bool {
            until { (card(name).value as? String)?.hasSuffix(place) == true }
        }
        expect(card("Harbor"), "There are no cards")
        XCTAssertTrue(says("1 of 3", "Harbor") && says("2 of 3", "Cedar"), "It doesn't say its place")
        let (first, second) = (card("Harbor").frame, card("Cedar").frame)
        card("Harbor").press(forDuration: 0.8)
        chooseMenuItem("Move right")
        XCTAssertTrue(says("2 of 3", "Harbor") && says("1 of 3", "Cedar"), "It doesn't say its new place")
        XCTAssertTrue(
            until { card("Harbor").frame == second && card("Cedar").frame == first },
            "\(card("Harbor").frame) instead of \(second)")
        XCTAssertEqual(
            threads.buttons.matching(identifier: "pinned").allElementsBoundByIndex.map(\.label),
            ["Cedar Coordinator", "Harbor Coordinator", "Moss Coordinator"], "They're gone through in another order")
        card("Harbor").tap()
        expectThread("Harbor Coordinator", "A touch where it is opens another")
    }

    #if os(visionOS)
        /// What's around the window is there, large enough to look at, and says what it does.
        func testSaysWhatTheButtonsAroundTheWindowDo() throws {
            try begin(in: .toggle)
            expect(conversation, "The app doesn't show the messages")
            for tab in ["Inbox", "Work", "Projects", "Search"] {
                XCTAssertTrue(tabButton(tab).exists && tabButton(tab).isHittable, "“\(tab)” isn't there")
            }
            let names = ["New thread", "Open in its own window", "Servers and settings"]
            for name in names + [app.buttons["details"].firstMatch.label] {
                let button = app.buttons[name].firstMatch
                expect(button, "Nothing is called “\(name)”", within: 5)
                XCTAssertTrue(button.isHittable, "“\(name)” can't be reached")
                XCTAssertGreaterThanOrEqual(min(button.frame.width, button.frame.height), 44, name)
            }
            let silent = app.buttons.allElementsBoundByIndex.compactMap { try? $0.snapshot() }
                .filter { $0.label.isEmpty && !$0.frame.isEmpty }
            XCTAssertTrue(silent.isEmpty, "\(silent.map { "\($0.identifier) \($0.frame)" })")
        }
    #endif
}
