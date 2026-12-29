import XCTest

/// Taps through the app against a real server, which the environment names:
/// TEST_RUNNER_BB_SERVER is the address of stand-in-server.mjs, and
/// TEST_RUNNER_BB_CONNECT the same one at localhost, where it's a bb connect.
@MainActor
final class SmokeTests: XCTestCase {
    let app = XCUIApplication()
    var isListAtTop = false

    override func setUp() async throws {
        continueAfterFailure = false
        #if os(iOS)
            // One that failed may have left it on its side.
            if UIDevice.current.userInterfaceIdiom == .pad {
                XCUIDevice.shared.orientation = .portrait
            }
        #endif
    }

    override func tearDown() async throws {
        guard testRun?.totalFailureCount != 0 else { return }
        // XCTest would take several a second of every test, which takes time.
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.lifetime = .keepAlways
        add(picture)
        // Whatever went wrong, the next one is spared it.
        quit()
    }

    func address(_ name: String) throws -> String {
        guard let value = ProcessInfo.processInfo.environment[name], !value.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_\(name) to run this.")
        }
        return value
    }

    func expect(_ element: XCUIElement, _ message: String, within seconds: Double = 20) {
        guard !element.comes(within: seconds) else { return }
        XCTFail("\(message)\n\(app.debugDescription)")
    }

    /// The app's list of threads. Others name threads, too.
    var threads: XCUIElementQuery { app.collectionViews.matching(identifier: "threads") }

    /// By the whole row, which has a time at least to tell. The words in it are
    /// there for tests too, and may name another thread.
    func thread(_ title: String) -> XCUIElement {
        threads.cells.staticTexts
            .matching(NSPredicate(format: "label == %@ AND value != nil AND value != ''", title))
            .firstMatch
    }

    /// Whether a row says so, besides what the thread is called.
    func says(_ words: String, _ title: String) -> Bool {
        until { ((try? thread(title).snapshot())?.value as? String)?.contains(words) == true }
    }

    /// Whether it stops to. A list beside the thread asks for news every few seconds.
    func stopsSaying(_ words: String, _ title: String, within seconds: Double = 15) -> Bool {
        until(within: seconds) {
            guard let value = (try? thread(title).snapshot())?.value as? String else { return false }
            return !value.contains(words)
        }
    }

    /// The app's own view of a thread's messages.
    var conversation: XCUIElement { app.scrollViews["conversation"].firstMatch }

    /// Scrolls the list to a thread, which a small screen has below or behind
    /// the search field.
    func listed(_ title: String) -> XCUIElement {
        showList()
        return listed(thread(title), title)
    }

    func listed(_ row: XCUIElement, _ title: String) -> XCUIElement {
        expect(threads.cells.firstMatch, "The native list didn't load")
        // From the top, unless it's in view already.
        var wasInView = row.exists && !isUnderTheBar(row)
        if !wasInView { showTopOfList() }
        var last = CGFloat.infinity
        let floor = min(app.frame.maxY - 90, fieldBelow ?? .infinity)
        for _ in 0..<10 {
            if let bottom = row.place?.maxY {
                // It stops moving where the list ends, clear of the field.
                if bottom < floor || bottom == last { return row }
                last = bottom
            } else if wasInView {
                // What's new in a thread can take it to another place meanwhile.
                wasInView = false
                isListAtTop = false
                showTopOfList()
                continue
            }
            scrollList()
        }
        XCTFail("“\(title)” isn't in the list\n\(app.debugDescription)")
        return row
    }

    /// Where an iPhone's field to search in begins, which is over the end of the list.
    private var fieldBelow: CGFloat? {
        guard let top = app.searchFields.firstMatch.place?.minY, top > app.frame.midY else { return nil }
        return top
    }

    /// Whether it's above the list, or what's over the list would take a tap on it.
    private func isUnderTheBar(_ row: XCUIElement) -> Bool {
        guard let place = row.place else { return false }
        return place.minY < threads.firstMatch.frame.minY
    }

    /// Takes back what put a thread away. The offer slides in over the button for
    /// a new thread, and the thread may come back out of view.
    private func undo(_ title: String) {
        let button = app.buttons["Undo"].firstMatch
        button.rest()
        button.tap()
        if !thread(title).comes(within: 3) { _ = listed(title) }
    }

    func showTopOfList() {
        guard !isListAtTop else { return }
        var last = ""
        for _ in 0..<12 {
            // Rows of one height may come to stand where others did.
            let row = threads.cells.firstMatch
            let words = row.staticTexts.firstMatch
            let top = "\(row.frame.minY) \(words.exists ? words.label : "")"
            if top == last { break }
            last = top
            scroll(threads.firstMatch, down: false)
        }
        isListAtTop = true
    }

    private func scrollList() {
        isListAtTop = false
        scroll(threads.firstMatch)
    }

    /// Scrolls until it's clear of the lower edge. XCTest would tap what has only
    /// its first line in view, and miss.
    func reach(_ element: XCUIElement, in view: XCUIElement, down isDown: Bool = true) {
        let floor = fieldBelow ?? .infinity
        for _ in 0..<8 {
            if element.exists, element.isHittable,
                element.frame.maxY < min(view.frame.maxY - 40, app.frame.maxY - 40, floor)
            {
                return
            }
            scroll(view, down: isDown)
        }
    }

    /// Goes on by half of what's in view.
    func scroll(_ view: XCUIElement, down isDown: Bool = true) {
        #if os(visionOS)
            if isDown { view.swipeUp(velocity: .slow) } else { view.swipeDown(velocity: .slow) }
        #else
            // From the app's corner, or XCTest looks for the view five more times.
            let frame = view.frame
            let corner = app.coordinate(withNormalizedOffset: .zero)
            let low = corner.withOffset(
                CGVector(dx: frame.midX, dy: frame.minY + frame.height * 0.75))
            let high = corner.withOffset(
                CGVector(dx: frame.midX, dy: frame.minY + frame.height * 0.25))
            (isDown ? low : high).press(
                forDuration: 0, thenDragTo: isDown ? high : low, withVelocity: .fast,
                thenHoldForDuration: 0)
        #endif
    }

    /// Typed keys count as a real keyboard's, for which the one on the screen
    /// goes, only to come back a moment later and move everything twice.
    private func settle() { sleep(2) }

    /// In the bar over a thread. It opens the thread's header.
    var threadTitle: XCUIElement { app.buttons["thread-title"].firstMatch }
    /// In that header.
    var threadActions: XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'thread-actions'")).firstMatch
    }
    var threadHeader: XCUIElement {
        app.descendants(matching: .any)["thread-header"].firstMatch
    }

    func openHeader() {
        guard !threadActions.exists else { return }
        expect(threadTitle, "The thread has no title")
        threadTitle.rest()
        center(threadTitle).tap()
        expect(threadActions, "The header doesn't open", within: 5)
        threadActions.rest()
    }

    /// By a touch beside it.
    func closeHeader() {
        let beside = app.buttons["close-header"].firstMatch
        #if os(visionOS)
            let middle = (threadHeader.frame.maxY + beside.frame.maxY) / 2
            center(threadActions)
                .withOffset(CGVector(dx: 0, dy: threadActions.frame.midY - middle)).tap()
        #else
            beside.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
        #endif
        XCTAssertTrue(threadHeader.goes(), "A touch beside the header doesn't close it")
    }

    /// It's the page's menu, which has to be there.
    func openThreadActions() {
        openHeader()
        // Until then it has only what the app knows of the thread.
        expect(app.buttons["thread-actions"].firstMatch, "The page doesn't load")
        pressThreadActions()
    }

    func pressThreadActions() {
        #if os(visionOS)
            threadActions.tap()
        #else
            // Left to itself, XCTest may choose a point close to the top edge of an iPhone Duo.
            // There the system waits for a finger that comes in from outside, and keeps the tap.
            threadActions.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        #endif
    }

    /// Whether a thread is open, by what only the bar of one has.
    func expectThread(_ title: String, _ message: String) {
        #if os(visionOS)
            expect(app.navigationBars[title].firstMatch, message)
        #else
            expect(threadTitle, message)
        #endif
    }

    var details: XCUIElement {
        app.descendants(matching: .any)["thread-details"].firstMatch
    }

    /// Where there's room, they're open already.
    func openDetails() {
        // Beside a thread they come by themselves, and a tap then closes them.
        let isWide = app.frame.width > app.frame.height
        if details.exists || (isWide && details.comes(within: 2)) { return }
        let button = app.buttons["details"].firstMatch
        expect(button, "The thread has no button for its details", within: 5)
        button.tap()
        expect(details, "The details don't open", within: 5)
    }

    /// A row of the system's own menu, never one drawn by the page.
    func menuItem(_ title: String) -> XCUIElement {
        app.collectionViews.buttons[title].firstMatch
    }

    func choose(_ item: String, for title: String) {
        let row = listed(title)
        if row.place == nil { row.rest() }
        row.press(forDuration: 0.8)
        expect(menuItem(item), "The menu has no “\(item)”", within: 5)
        chooseMenuItem(item)
    }

    /// Menus come forward for a moment, and what's meant for them then may go past
    /// them.
    func chooseMenuItem(_ title: String) {
        // A tap on a menu that still opens may only close it.
        menuItem(title).rest()
        menuItem(title).tap()
        if !menuItem(title).goes(within: 2) { menuItem(title).tap() }
    }

    /// For elements in a page, which XCTest may find but call not hittable.
    /// On visionOS an offset counts from where XCTest would tap the element,
    /// its centre for most, not from its corner. And it counts upwards.
    private func center(_ element: XCUIElement) -> XCUICoordinate {
        #if os(visionOS)
            element.coordinate(withNormalizedOffset: .zero)
        #else
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        #endif
    }

    private func tapCenter(_ element: XCUIElement) { center(element).tap() }

    /// Points from its upper left corner, on every device.
    func place(_ x: Double, _ y: Double, in element: XCUIElement) -> XCUICoordinate {
        let corner = element.coordinate(withNormalizedOffset: .zero)
        #if os(visionOS)
            let size = element.frame.size
            return corner.withOffset(CGVector(dx: x - size.width / 2, dy: size.height / 2 - y))
        #else
            return corner.withOffset(CGVector(dx: x, dy: y))
        #endif
    }

    func inPage(_ name: String) -> XCUIElement {
        app.webViews.descendants(matching: .any)[name].firstMatch
    }

    func testChangesThreadsFromTheirMenu() throws {
        try begin()
        // The days don't move for it, but each menu offers the opposite then.
        for change in ["Read", "Unread", "Pin", "Unpin"] {
            choose(change, for: "Write onboarding docs")
        }

        choose("Rename…", for: "Upgrade the iOS build")
        let name = app.alerts.textFields.firstMatch
        expect(name, "Renaming doesn't ask for a name", within: 5)
        name.typeText(" again")
        app.alerts.buttons["Rename"].tap()

        expect(thread("Upgrade the iOS build again"), "The new name isn't listed", within: 5)
    }

    func testRemovesThreadsFromTheirMenu() throws {
        try begin()
        choose(scope: "Open")
        choose("Settle", for: "Review the release notes")
        expect(app.buttons["Undo"], "Settling offers no undo", within: 5)
        XCTAssertTrue(thread("Review the release notes").goes(), "It's still listed")
        undo("Review the release notes")

        choose("Delete…", for: "Review the release notes")
        expect(app.alerts["Delete thread?"], "Deleting doesn't ask first", within: 5)
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(
            thread("Review the release notes").goes(),
            "The deleted thread is still listed")

        choose("Settle", for: "Migrate billing to the new API")
        expect(app.alerts["Settle thread?"], "Settling children doesn't ask first", within: 5)
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(thread("Migrate billing to the new API").exists)

        choose("New title", for: "Migrate billing to the new API")
        expect(
            app.alerts.staticTexts["No title service is available."],
            "The server's reason isn't shown", within: 5)
    }

    /// Which threads the search tab lists.
    func choose(scope: String) {
        let button = app.segmentedControls["scope"].buttons[scope].firstMatch
        // It scrolls away with the list.
        if !button.exists { showTopOfList() }
        // If the plugin didn't answer at first, it's asked again after 30 seconds.
        expect(button, "There's no choice of “\(scope)”", within: 40)
        button.tap()
        isListAtTop = true
    }

    func testSnoozesAndWakesAThread() throws {
        try begin(undoTime: 2)
        let title = "Load product photos lazily"
        choose("Snooze", for: title)
        expect(app.buttons["Undo"], "Snoozing offers no undo", within: 5)
        // The end of the list moves down when the offer goes.
        XCTAssertTrue(app.buttons["Undo"].goes(within: 15), "The undo stays")
        choose(scope: "Snoozed")
        choose("Wake now", for: title)
        XCTAssertTrue(thread(title).goes(), "It's still among the snoozed ones")
        choose(scope: "Open")
        listed(title).press(forDuration: 0.8)
        // Nothing happened to it, so the plugin would let it rest for longer.
        expect(menuItem("Snooze until tomorrow"), "It isn't awake again", within: 5)
        XCTAssertFalse(menuItem("Wake now").exists)
    }

    func testMakesACoordinator() throws {
        try begin()
        let title = "Make the cart remember coupons"
        choose("Coordinator", for: title)
        choose(tab: "Projects")
        expect(thread(title), "It isn't a coordinator")
        choose("Coordinator", for: title)
        XCTAssertTrue(thread(title).goes(), "It's still a coordinator")
    }

    func testOpensAFamily() throws {
        try begin()
        _ = listed("Migrate billing to the new API")
        let fold = app.buttons["Show 2 child threads"].firstMatch
        if fold.comes(within: 3) { fold.tap() }
        _ = listed("Move the invoices")
        _ = listed("Migrate billing to the new API")
        app.buttons["Hide 2 child threads"].firstMatch.tap()
        XCTAssertTrue(
            thread("Move the invoices").goes(), "The family didn't fold")
        XCTAssertTrue(
            says("Pull request 214, draft, 3 running", "Migrate billing to the new API"),
            "The row doesn't show its pull request")
    }

    func testShowsPageMenusAsSystemMenus() throws {
        try begin(in: .toggle)
        expectThread("Add a dark mode toggle", "The page has no thread menu")
        expect(messageBox, "The thread didn't open")

        openThreadActions()
        expect(menuItem("Copy link"), "The page's menu didn't become a system menu", within: 5)
        #if os(iOS)
            XCTAssertGreaterThan(
                menuItem("Copy link").frame.maxX, app.frame.midX, "It isn't at its button")
        #endif
        chooseMenuItem("Copy link")
        XCTAssertTrue(menuItem("Copy link").goes())

        openThreadActions()
        expect(menuItem("Rename"), "The menu doesn't open a second time", within: 5)
        chooseMenuItem("Rename")
        expect(
            app.webViews.textFields["Thread name"].firstMatch,
            "Choosing an item didn't reach the page", within: 5)
    }

    func testAddsAServerAndOpensThreads() throws {
        try begin(isConnected: false)
        app.buttons["Add a server"].tap()
        let field = app.textFields["http://192.168.1.20:18524"]
        expect(field, "The address field is missing")
        field.tap()
        field.typeText(try address("BB_SERVER"))
        settle()
        app.buttons["Connect"].tap()
        choose(tab: "Search")
        listed("Add a dark mode toggle").tap()
        expect(
            conversation.staticTexts["Want me to make the change?"].firstMatch,
            "The thread didn't open")

        #if os(visionOS)
            app.buttons["open-current-thread-in-window"].tap()
            expect(
                app.buttons["Show in main window"].firstMatch,
                "The thread got no window of its own")
        #endif
    }

    /// The page's own sidebar never shows, so the app has what's only there.
    func testOpensTheSettingsOfBB() throws {
        try begin()
        expect(threads.cells.firstMatch, "The native list didn't load")
        let settings = app.buttons["settings"].firstMatch
        expect(settings, "The list has no menu")
        settings.tap()
        expect(menuItem("Plugins"), "The page's places are missing", within: 5)
        chooseMenuItem("Settings")
        let setting = app.webViews.staticTexts["Navigate to threads on creation"].firstMatch
        expect(setting, "The settings didn't open")
        XCTAssertFalse(inPage("Home").exists, "The page still has its rail")

        let section = app.webViews.links["Keyboard"].firstMatch
        let sections = app.buttons["Sections"].firstMatch
        _ = until { section.exists || sections.exists }
        if !section.exists {
            sections.tap()
            expect(section, "The settings' sections don't show", within: 5)
            // They slide in.
            section.rest()
        }
        tapCenter(section)
        // The first tap in a page is lost if it's on a link.
        if !setting.goes(within: 3) { tapCenter(section) }
        XCTAssertTrue(setting.goes(), "The section didn't open")
    }

    func testPairsThroughBBConnect() throws {
        let connect = try address("BB_CONNECT")
        try begin(
            isConnected: false, links: "bbvision://pair?code=ABCD-1234&apex=\(connect)")
        let pair = app.buttons["Pair"]
        expect(pair, "The pairing link didn't open the form")
        expect(app.staticTexts["Pairs with \(connect)"].firstMatch, "It doesn't say with whom")
        pair.tap()
        choose(tab: "Search")
        listed("Add a dark mode toggle").tap()
        expect(messageBox, "The page isn't signed in to the paired server")
    }

    /// Whether what a thread waits for unfolds in it, as beside a list on an iPad
    /// and Apple Vision Pro, rather than being a card.
    var hasPanel: Bool {
        #if os(visionOS)
            true
        #else
            UIDevice.current.userInterfaceIdiom == .pad
        #endif
    }

    var messageBox: XCUIElement { app.textViews["message-box"].firstMatch }

    var message: String { messageBox.value as? String ?? "" }

    /// In the message box, without a draft from before.
    func startWriting() {
        expect(messageBox, "There's no message box")
        // The one of the page before may still be on its way out.
        _ = until { messageBox.isHittable }
        tapBesideDraft()
        expect(app.buttons["composer-add"].firstMatch, "The box didn't open", within: 5)
        guard messageBox.value as? String != "" else { return }
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: message.count))
        XCTAssertEqual(message, "", "The draft from before stays")
    }

    /// A tap is lost while the thread still slides in.
    private func tapBesideDraft() {
        tapOnceBesideDraft()
        #if os(iOS)
            if !app.keyboards.firstMatch.comes(within: 1.5) { tapOnceBesideDraft() }
        #endif
        waitForKeyboard()
    }

    /// To go on at the end of a draft. XCTest itself would tap its first
    /// character, and visionOS counts from there.
    private func tapOnceBesideDraft() {
        #if os(visionOS)
            messageBox.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0)).tap()
        #else
            messageBox.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        #endif
    }

    /// Whether what's typed goes to a message box. Behind a sheet there may be another.
    private var hasKeyboard: Bool {
        app.textViews.matching(identifier: "message-box").matching(
            NSPredicate(format: "hasKeyboardFocus == true")
        ).firstMatch.exists
    }

    /// Until the box has moved up above it.
    private func waitForKeyboard() {
        XCTAssertTrue(until { hasKeyboard }, "What's typed goes elsewhere")
        waitForKeyboardToSettle()
        // On Vision Pro it opens in the room, away from the window.
        #if !os(visionOS)
            let (send, keyboard) = (app.buttons["send-message"].firstMatch, app.keyboards.firstMatch)
            XCTAssertTrue(
                until { !keyboard.exists || send.frame.maxY < keyboard.frame.minY }, "The keyboard covers the box")
        #endif
    }

    func testWritesInTheAppsMessageBox() throws {
        try begin(in: .search)
        startWriting()
        app.typeText("One")
        XCTAssertEqual(message, "One")
        for name in ["composer-add", "send-message"] {
            // It moves up with the keyboard, perhaps between one look and the next.
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(
                until { abs(button.frame.midY - messageBox.frame.midY) <= 2 },
                "\(name) isn't in the row: \(button.frame), \(messageBox.frame)")
        }

        #if os(iOS)
            // A tap on the messages ends writing, and the draft stays.
            // At the edge of what's in view, where there's nothing to open: the
            // scroll view itself goes on under the list of an iPad.
            app.otherElements["conversation"].firstMatch
                .coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.25)).tap()
            XCTAssertTrue(
                app.keyboards.firstMatch.goes(), "The keyboard stays")
            // It comes down after the keyboard.
            messageBox.rest()
            tapBesideDraft()
        #endif
        app.typeText(" two ")
        XCTAssertEqual(message, "One two ", "Writing didn't go on at the end")

        settle()
        waitForKeyboard()
        app.buttons["composer-add"].firstMatch.tap()
        expect(menuItem("Skills"), "The menu has no skills", within: 5)
        // By its place, once it stands still. XCTest may find it hidden, and
        // then puts the keyboard away to look for it.
        menuItem("Skills").rest()
        tapCenter(menuItem("Skills"))
        XCTAssertTrue(until { message == "One two /" }, "The box has “\(message)”")
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2))
        XCTAssertTrue(until { message == "One two" }, "The box has “\(message)”")

        app.buttons["send-message"].firstMatch.tap()
        XCTAssertTrue(until(within: 10) { message.isEmpty }, "The box still has “\(message)”")
        expect(
            conversation.staticTexts["One two"].firstMatch, "The message wasn't sent")
    }

    func testShowsThePagesButtonsInTheBar() throws {
        try begin(in: .toggle)
        let talk = app.buttons["Talk to bb"].firstMatch
        expect(talk, "The plugin's button isn't in the bar")
        talk.tap()
        let mute = app.buttons["Mute"].firstMatch
        expect(mute, "The plugin wasn't told", within: 5)
        mute.press(forDuration: 1)
        expect(menuItem("Hang up"), "Holding the button offers no choices", within: 5)
        chooseMenuItem("Hang up")
        expect(talk, "The plugin's choice wasn't told", within: 5)

        openThreadActions()
        expect(menuItem("Copy link"), "bb's items are missing", within: 5)
        XCTAssertTrue(menuItem("Share…").exists, "The app's own items are missing")
    }

    func testStartsANewThread() throws {
        try begin()
        expect(threads.cells.firstMatch, "The native list didn't load")
        app.buttons["New thread"].firstMatch.tap()
        expect(messageBox, "The page for a new thread has no message box")
        // Where there's room, the thread before it stays behind the sheet.
        expect(app.buttons["project"].firstMatch, "It isn't a new thread")
    }

    #if os(iOS)
        func testGoesBackToTheListFromAThread() throws {
            layDown()
            try begin()
            let title = "Add a dark mode toggle"
            let row = listed(title)
            row.tap()
            expect(messageBox, "The thread didn't open")
            if !row.exists || !row.isHittable {
                let back = app.buttons["BackButton"].firstMatch
                expect(back, "There's no way back to the list", within: 5)
                back.tap()
                expect(app.buttons["New thread"].firstMatch, "The list didn't come back")
                XCTAssertTrue(row.isHittable)
                // The same thread opens again, and a swipe goes back as well.
                row.tap()
                expect(messageBox, "The thread doesn't open a second time")
                XCTAssertFalse(row.exists && row.isHittable)
                let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
                edge.press(
                    forDuration: 0.05,
                    thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
                expect(row, "The swipe didn't go back")
                XCTAssertTrue(row.isHittable)
            } else {
                let hide = app.buttons["Hide Sidebar"].firstMatch
                try XCTSkipUnless(hide.exists, "The list has half of the display to itself.")
                hide.tap()
                XCTAssertTrue(until { !row.isHittable }, "The list didn't make room")
                app.buttons["Show Sidebar"].firstMatch.tap()
                XCTAssertTrue(until { row.isHittable }, "The list didn't come back")
            }
        }

        func testGoesOnToTheNextThread() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "The list hides the page.")
            layDown()
            try begin()
            choose(scope: "Open")
            let title = "Fix the flaky checkout test"
            listed(title).tap()
            expect(app.navigationBars[title], "The thread didn't open")
            // Which one is next depends on how old they are by now.
            let place = thread(title).frame.minY
            let below = [
                "Speed up the search index", "Add a dark mode toggle", "Upgrade the iOS build",
                "Write onboarding docs", "Make the cart remember coupons",
            ].map(thread).filter { $0.exists && $0.frame.minY > place }
            let next = try XCTUnwrap(below.min { $0.frame.minY < $1.frame.minY }).label
            choose("Settle", for: title)
            XCTAssertTrue(until(within: 15) { thread(next).isSelected }, "It doesn't go on to “\(next)”")
            undo(title)
        }

        func testOpensAThreadInItsOwnWindowAndReturns() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "Only an iPad has windows.")
            addTeardownBlock { @MainActor [app] in
                // Left open, it would be what the next test starts with.
                let button = app.buttons["Show in main window"].firstMatch
                if button.exists { button.tap() }
                // A closed one stays for a while, and would be found first.
                self.quit()
            }
            layDown()
            try begin()
            let title = "Add a dark mode toggle"
            choose("Open in new window", for: title)
            expect(messageBox, "The new window doesn't show the thread")
            expect(app.navigationBars[title], "The new window doesn't name the thread", within: 5)
            XCTAssertFalse(thread(title).isHittable, "The new window has a list")
            app.buttons["Show in main window"].firstMatch.tap()
            // Not looked up in the page: the closed one's takes 30 seconds to give up.
            let row = thread(title)
            XCTAssertTrue(
                until(within: 60) { row.isHittable }, "The main window doesn't come back")
            XCTAssertTrue(row.isSelected, "The main window doesn't show the thread")

            choose("Open in new window", for: title)
            let button = app.buttons["Show in main window"].firstMatch
            expect(button, "It opens only once")
            expect(messageBox, "The window comes back without its page")
            button.tap()
            _ = listed(title)
        }

        func testSwipesAThread() throws {
            try begin(at: "Work")
            let title = "Write onboarding docs"
            listed(title).swipeLeft()
            expect(app.buttons["Settle"].firstMatch, "Swiping doesn't offer to settle", within: 5)
            app.buttons["Settle"].firstMatch.tap()
            expect(app.buttons["Undo"], "Settling offers no undo", within: 5)
            undo(title)
        }
    #endif
}
