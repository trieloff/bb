import XCTest

/// The app for someone who can't see the screen: the system's own audit of the main screens,
/// and what VoiceOver goes through in a thread.
extension SmokeTests {
    // MARK: - The audit

    /// Has the system look at what's on the screen once it stands still, and says all it finds
    /// at once.
    private func audit(
        _ screen: String, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        standStill()
        var findings = try strays().map(\.description)
        let bars = bars
        let flexible = flexible
        for kinds in Self.audits {
            try app.performAccessibilityAudit(for: kinds) { issue in
                let element = try? issue.element?.snapshot()
                if let element, self.isExcused(issue, element, bars: bars, flexible: flexible) { return true }
                let place = element.map { "\($0.frame.integral)" } ?? "no element: \(issue.detailedDescription)"
                findings.append(
                    "\(issue.compactDescription) [\(issue.auditType.rawValue)]: “\(element?.label ?? "")” "
                        + "\(element?.identifier ?? "") type \(element?.elementType.rawValue ?? 0) \(place)")
                return true
            }
        }
        XCTAssertTrue(
            findings.isEmpty, "\(screen):\n" + findings.sorted().joined(separator: "\n"), file: file, line: line)
    }

    /// One after the other. The one for larger text sets another size, for which a list makes its
    /// rows anew: what the others found in the same go then names no element any more.
    private static var audits: [XCUIAccessibilityAuditType] {
        #if os(visionOS)
            [audited]
        #else
            [audited.subtracting(.dynamicType), .dynamicType]
        #endif
    }

    /// Until all that's there has kept its words and its place for a second. A list still takes
    /// in older threads and what its rows say after its first rows are there.
    private func standStill() {
        func words(_ element: any XCUIElementSnapshot) -> [String] {
            ["\(element.label) \(element.frame)"] + element.children.flatMap(words)
        }
        var last: [String] = []
        var since = Date.now
        _ = until(within: 10) {
            let next = (try? app.snapshot()).map(words) ?? []
            if next != last { (last, since) = (next, .now) }
            return !last.isEmpty && Date.now.timeIntervalSince(since) > 1
        }
    }

    /// All but two kinds:
    /// - Text that would be cut off if it were larger. Rows and cards are as high whatever is in
    ///   them, so words end in "…" by design. VoiceOver has all of them.
    /// - Text in a picture of the screen that no element has. Rows say all that's in them as one,
    ///   and what a drawing has on it, such as the days below the water, in a sentence.
    private static var audited: XCUIAccessibilityAuditType {
        #if os(visionOS)
            .all.subtracting([.elementDetection])
        #else
            .all.subtracting([.textClipped, .elementDetection])
        #endif
    }

    /// What lies over a list or a thread. That shows through the glass, blurred.
    private var bars: [CGRect] {
        let bars = [app.navigationBars, app.tabBars, app.toolbars, app.searchFields].map(\.firstMatch)
        let box = [messageBox, app.descendants(matching: .any)["thread-strip"].firstMatch]
        return (bars + box).filter(\.exists).map { $0.frame.insetBy(dx: -40, dy: -32) }
    }

    /// Where words have a largest size or another layout for large ones, by what they're in.
    private var flexible: [CGRect] {
        let isFlexible = NSPredicate(
            format: "identifier BEGINSWITH 'pile-' OR identifier IN {'snoozed', 'put-off', 'up-next-waking', 'thread-title'}")
        // A bar's title stops growing before it needs the bar's height for itself.
        let title = app.descendants(matching: .any)["list-title"].firstMatch
        return app.buttons.matching(isFlexible).allElementsBoundByIndex.compactMap(\.place)
            + [title].compactMap(\.place)
    }

    private static let days = Set(Calendar.current.shortWeekdaySymbols)
    private static let shortcuts: Set = ["Next card", "Card before", "Undo", "Previous", "Next", "Close"]

    private func isExcused(
        _ issue: XCUIAccessibilityAuditIssue, _ element: any XCUIElementSnapshot, bars: [CGRect], flexible: [CGRect]
    ) -> Bool {
        switch issue.auditType {
        case .contrast:
            // The system's grey for what's secondary. Increase Contrast makes it darker.
            issue.compactDescription.contains("nearly")
                // Nobody reads it there: one scrolls it out from under the bar.
                || bars.contains { $0.intersects(element.frame) } || !app.frame.contains(element.frame)
                // Buttons nobody sees, in the middle, which give a keyboard its shortcuts.
                || Self.shortcuts.contains(element.label) && abs(element.frame.midX - app.frame.midX) < 2
        case .sufficientElementDescription:
            // What someone wrote, and names: of a file, or of a model with its number.
            element.elementType != .image
                && (element.label.contains("://") || element.label.contains(/\.\w{2,4}$/)
                    || element.label.wholeMatch(of: /[\w.-]*\d[\w.-]*/) != nil)
        case .hitRegion:
            // Only words. What's touched is the row they're in, or the page behind.
            [.other, .staticText].contains(element.elementType)
        default:
            #if os(visionOS)
                false
            #else
                // The days below the water are part of the drawing, which VoiceOver has in a sentence.
                issue.auditType == .dynamicType
                    && (flexible.contains { $0.intersects(element.frame) } || Self.days.contains(element.label))
            #endif
        }
    }

    func testAuditsTheInbox() throws {
        layDown()
        try begin(at: "Inbox", having: .queue)
        let card = NSPredicate(format: "identifier IN {'card', 'panel'}")
        expect(app.descendants(matching: .any).matching(card).firstMatch, "Nothing waits")
        try audit("The Inbox with a card")
    }

    func testAuditsTheEmptyInbox() throws {
        layDown()
        try begin(at: "Inbox", having: .calm)
        expect(app.descendants(matching: .any)["up-next-automation"].firstMatch, "Nothing comes")
        try audit("The Inbox when nothing waits")
    }

    func testAuditsWork() throws {
        layDown()
        try begin(at: "Work", inACrowd: true)
        expect(thread("Weekly numbers"), "There's no work")
        try audit("Work")
    }

    func testAuditsProjects() throws {
        layDown()
        try begin(at: "Projects", inACrowd: true, pinning: ["thr_coord_harbor", "thr_coord_cedar"])
        expect(threads.buttons["pinned"].firstMatch, "There are no cards")
        try audit("Projects")
    }

    func testAuditsSearch() throws {
        layDown()
        try begin()
        expect(threads.cells.firstMatch, "The native list didn't load")
        try audit("Search")
    }

    func testAuditsAThread() throws {
        layDown()
        try begin(in: .toggle, waitingWith: Pending(rows: ["pictures", "links", "table-load", "report", "steps"]))
        expect(conversation, "The app doesn't show the messages")
        expect(conversation.descendants(matching: .any)["run"].firstMatch, "Nothing was done")
        try audit("A thread")
    }

    func testAuditsTheDetails() throws {
        layDown()
        try begin(in: .toggle)
        openDetails()
        details.rest()
        try audit("A thread's details")
    }

    func testAuditsAPicture() throws {
        layDown()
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
            layDown()
            try begin(in: .toggle)
            expect(messageBox, "The thread didn't open")
            app.typeKey("k", modifierFlags: .command)
            let field = app.textFields["palette-field"].firstMatch
            expect(field, "⌘K doesn't open the palette")
            try audit("The palette")
            field.typeText("garden")
            let project = app.buttons.matching(
                NSPredicate(format: "identifier == 'palette-row' AND label CONTAINS 'New thread'"))
            expect(project.firstMatch, "There's no project")
            try audit("The palette with a project")
        }
    #endif

    // MARK: - With VoiceOver

    /// Galleries, steps, links and tables are one thing each, and what the person wrote is a
    /// heading that says so.
    func testGoesThroughAThreadWithVoiceOver() throws {
        try begin(
            in: .toggle, waitingWith: Pending(rows: ["pictures", "links", "table-load", "steps"]),
            looking: ["voice"])
        let turn = conversation.descendants(matching: .any)["turn"].firstMatch
        expect(turn, "What the person wrote is no heading")
        XCTAssertEqual(turn.label, "You: Add a dark mode toggle to the settings screen.")
        for group in ["pictures", "links", "table", "run"] {
            let whole = conversation.descendants(matching: .any).matching(identifier: group).firstMatch
            expect(whole, "There's no \(group)")
            // What it hides is there for tests all the same; `VoiceOverTests` sees what isn't.
            let stop = whole.descendants(matching: .any).matching(identifier: "one-stop")
            XCTAssertTrue(until { stop.count == 1 }, "\(group) has \(stop.count) stops")
            XCTAssertTrue(until { !stop.firstMatch.label.isEmpty }, "\(group) doesn't say what it is")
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
            let buttons = app.buttons.allElementsBoundByIndex.compactMap { try? $0.snapshot() }
                .filter { !$0.frame.isEmpty }
            let named = buttons.filter { !$0.label.isEmpty }.map(\.frame)
            // Some have parts, which are buttons as well.
            let silent = buttons.filter { button in
                button.label.isEmpty && !named.contains { $0.contains(button.frame) }
            }
            XCTAssertTrue(silent.isEmpty, "\(silent.map { "\($0.identifier) \($0.frame)" })")
        }
    #endif
}
