import XCTest

/// Taps through the app against a real server, which the environment names:
/// TEST_RUNNER_BB_SERVER is the address of stand-in-server.mjs, and
/// TEST_RUNNER_BB_CONNECT the same one at localhost, where it's a bb connect.
@MainActor
final class SmokeTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws { continueAfterFailure = false }

    private func launch(links: String = "") {
        // An empty server list, whatever an earlier run saved: "[]" as data.
        app.launchArguments = ["-servers", "<5b5d>", "-openLinks", links]
        app.launch()
    }

    private func address(_ name: String) throws -> String {
        guard let value = ProcessInfo.processInfo.environment[name], !value.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_\(name) to run this.")
        }
        return value
    }

    private func expect(_ element: XCUIElement, _ message: String, within seconds: Double = 20) {
        guard !element.waitForExistence(timeout: seconds) else { return }
        XCTFail("\(message)\n\(app.debugDescription)")
    }

    /// Starts with the server already added.
    private func launchConnected() throws {
        let profile = """
            [{"id":"test","label":"Test","serverURL":"\(try address("BB_SERVER"))","mode":"direct"}]
            """
        let hex = Data(profile.utf8).map { String(format: "%02x", $0) }.joined()
        app.launchArguments = ["-servers", "<\(hex)>", "-activeServer", "test"]
        app.launch()
    }

    private func thread(_ title: String) -> XCUIElement {
        app.cells.staticTexts[title].firstMatch
    }

    /// A row of the system's own menu, never one drawn by the page.
    private func menuItem(_ title: String) -> XCUIElement {
        app.collectionViews.buttons[title].firstMatch
    }

    private func choose(_ item: String, for title: String) {
        expect(thread(title), "“\(title)” isn't in the list")
        thread(title).press(forDuration: 1.2)
        expect(menuItem(item), "The menu has no “\(item)”", within: 5)
        menuItem(item).tap()
    }

    /// For elements in a page, which XCTest may find but call not hittable.
    /// On visionOS an offset of zero is an element's centre, not its corner.
    private func center(_ element: XCUIElement) -> XCUICoordinate {
        #if os(visionOS)
            element.coordinate(withNormalizedOffset: .zero)
        #else
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        #endif
    }

    private func tapCenter(_ element: XCUIElement) { center(element).tap() }

    private func inPage(_ name: String) -> XCUIElement {
        app.webViews.descendants(matching: .any)[name].firstMatch
    }

    func testChangesThreadsFromTheirMenu() throws {
        try launchConnected()
        choose("Mark read", for: "Write onboarding docs")
        choose("Mark unread", for: "Write onboarding docs")
        choose("Pin", for: "Write onboarding docs")
        choose("Unpin", for: "Write onboarding docs")

        choose("Rename…", for: "Upgrade the iOS build")
        let name = app.alerts.textFields.firstMatch
        expect(name, "Renaming doesn't ask for a name", within: 5)
        name.typeText(" again")
        app.alerts.buttons["Rename"].tap()

        expect(thread("Upgrade the iOS build again"), "The new name isn't listed", within: 5)
    }

    func testRemovesThreadsFromTheirMenu() throws {
        try launchConnected()
        choose("Archive", for: "Review the release notes")
        let undo = app.buttons["Undo"]
        expect(undo, "Archiving offers no undo", within: 5)
        XCTAssertFalse(thread("Review the release notes").exists)
        undo.tap()

        choose("Delete…", for: "Review the release notes")
        expect(app.alerts["Delete thread?"], "Deleting doesn't ask first", within: 5)
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(
            thread("Review the release notes").waitForNonExistence(timeout: 5),
            "The deleted thread is still listed")

        choose("Archive", for: "Migrate billing to the new API")
        expect(app.alerts["Archive thread?"], "Archiving children doesn't ask first", within: 5)
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(thread("Migrate billing to the new API").exists)

        choose("Regenerate title", for: "Migrate billing to the new API")
        expect(
            app.alerts.staticTexts["No title service is available."],
            "The server's reason isn't shown", within: 5)
    }

    func testShowsPageMenusAsSystemMenus() throws {
        try launchConnected()
        let title = "Add a dark mode toggle"
        expect(thread(title), "The native list didn't load")
        thread(title).tap()
        // WebKit reports a button with a menu as a pop-up button of its own kind.
        let more = inPage("Thread actions")
        expect(more, "The page has no thread menu")

        tapCenter(more)
        expect(menuItem("Copy link"), "The page's menu didn't become a system menu", within: 5)
        menuItem("Copy link").tap()
        XCTAssertTrue(menuItem("Copy link").waitForNonExistence(timeout: 5))

        tapCenter(more)
        expect(menuItem("Rename"), "The menu doesn't open a second time", within: 5)
        menuItem("Rename").tap()
        expect(
            app.webViews.textFields["Thread name"].firstMatch,
            "Choosing an item didn't reach the page", within: 5)
    }

    func testAddsAServerAndOpensThreads() throws {
        let server = try address("BB_SERVER")
        launch()
        app.buttons["Add a server"].tap()
        let field = app.textFields["http://192.168.1.20:18524"]
        expect(field, "The address field is missing")
        field.tap()
        field.typeText(server)
        app.buttons["Connect"].tap()
        #if os(visionOS)
            expect(app.webViews.staticTexts["Ask anything."].firstMatch, "The page didn't open")
        #endif

        let thread = app.staticTexts["Add a dark mode toggle"].firstMatch
        expect(thread, "The native list didn't load")
        thread.tap()
        expect(
            app.webViews.staticTexts["Add a dark mode toggle"].firstMatch,
            "The page didn't go to the thread")

        #if os(visionOS)
            app.buttons["open-current-thread-in-window"].tap()
            expect(
                app.buttons["Show in the main window"].firstMatch,
                "The thread got no window of its own")
        #endif
    }

    #if os(visionOS)
    func testLongPressInThePageOpensASystemMenu() throws {
        try launchConnected()
        let item = app.webViews.descendants(matching: .any)["Plugins"].firstMatch
        expect(item, "The page's rail is missing")
        item.coordinate(withNormalizedOffset: .zero).press(forDuration: 1.2)
        expect(menuItem("Hide from rail"), "The long press opened no system menu", within: 5)
        // Beside the menu: it closes here and in the page, which can be used again.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.1)).tap()
        expect(item, "The page is still covered", within: 5)
        item.coordinate(withNormalizedOffset: .zero).press(forDuration: 1.2)
        expect(menuItem("Hide from rail"), "The menu doesn't open again", within: 5)
    }
    #endif

    func testPairsThroughBBConnect() throws {
        let connect = try address("BB_CONNECT")
        launch(links: "bbvision://pair?code=ABCD-1234&apex=\(connect)")
        let pair = app.buttons["Pair"]
        expect(pair, "The pairing link didn't open the form")
        XCTAssertTrue(app.staticTexts["This code pairs with \(connect)."].exists)
        pair.tap()
        expect(
            app.staticTexts["Add a dark mode toggle"].firstMatch,
            "The native list isn't signed in to the paired server")
        #if os(visionOS)
            expect(
                app.webViews.staticTexts["Ask anything."].firstMatch,
                "The page isn't signed in to the paired server")
        #else
            app.staticTexts["Add a dark mode toggle"].firstMatch.tap()
            expect(inPage("Thread actions"), "The page isn't signed in to the paired server")
        #endif
    }

    #if os(iOS)
        func testGoesBackToTheListFromAThread() throws {
            try launchConnected()
            let title = "Add a dark mode toggle"
            expect(thread(title), "The native list didn't load")
            thread(title).tap()
            // Whatever its shortcut, the page's button for its own sidebar.
            let button = app.webViews.buttons.matching(
                NSPredicate(format: "label BEGINSWITH 'Toggle sidebar'")
            ).firstMatch
            expect(button, "The page has no button for the list")
            let isAlone = !thread(title).isHittable
            tapCenter(button)
            if isAlone {
                expect(app.buttons["New thread"].firstMatch, "The list didn't come back")
                XCTAssertTrue(thread(title).isHittable)
                // The same thread opens again, and a swipe goes back as well.
                thread(title).tap()
                expect(button, "The thread doesn't open a second time")
                XCTAssertFalse(thread(title).isHittable)
                let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
                edge.press(
                    forDuration: 0.05,
                    thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
                expect(app.buttons["New thread"].firstMatch, "The swipe didn't go back")
            } else {
                XCTAssertTrue(
                    thread(title).waitForNonExistence(timeout: 5), "The list didn't make room")
                tapCenter(button)
                expect(thread(title), "The list didn't come back")
            }
        }

        func testOpensAThreadInItsOwnWindowAndReturns() throws {
            try XCTSkipUnless(
                UIDevice.current.userInterfaceIdiom == .pad, "Only an iPad has windows.")
            try launchConnected()
            let title = "Add a dark mode toggle"
            choose("Open in its own window", for: title)
            expect(inPage("Thread actions"), "The new window doesn't show the thread")
            XCTAssertFalse(thread(title).isHittable, "The new window has a list")
            // The main window's page is still there, behind this one.
            let button = app.webViews.buttons.matching(
                NSPredicate(format: "label BEGINSWITH 'Toggle sidebar'")
            ).allElementsBoundByIndex.first { $0.isHittable }
            tapCenter(try XCTUnwrap(button, "The page has no button for the list"))
            let isBack = expectation(
                for: NSPredicate(format: "isHittable == true"), evaluatedWith: thread(title))
            wait(for: [isBack], timeout: 10)
            // Not looked up in the page: the closed one's no longer answers.
            let row = app.cells.containing(.staticText, identifier: title).firstMatch
            XCTAssertTrue(row.isSelected, "The main window doesn't show the thread")
        }

        func testSwipesAThread() throws {
            try launchConnected()
            let title = "Write onboarding docs"
            expect(thread(title), "The native list didn't load")
            thread(title).swipeLeft()
            expect(app.buttons["Archive"].firstMatch, "Swiping offers no archive", within: 5)
            app.buttons["Archive"].firstMatch.tap()
            expect(app.buttons["Undo"], "Archiving offers no undo", within: 5)
            app.buttons["Undo"].tap()
            expect(thread(title), "Undo didn't bring the thread back", within: 5)
        }
    #endif
}
