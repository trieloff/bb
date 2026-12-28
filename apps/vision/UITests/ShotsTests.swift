import XCTest

/// The latest screenshots behind the plus button. The stand-in server puts pictures of its
/// own into the simulator's photos.
extension SmokeTests {
    private var add: XCUIElement { app.buttons["composer-add"].firstMatch }
    private var tray: XCUIElement { app.otherElements["shots"].firstMatch }
    private var shots: XCUIElementQuery { tray.images.matching(identifier: "PXGGridLayout-Info") }

    private struct Shots: Encodable { let device: String; let names: [String] }

    private func take(_ names: String...) throws {
        let device = try XCTUnwrap(ProcessInfo.processInfo.environment["SIMULATOR_UDID"])
        try ask("shots", JSONEncoder().encode(Shots(device: device, names: names)))
    }

    private func switchThemOn() {
        expect(add, "The message box has no plus")
        add.tap()
        expect(menuItem("Recent screenshots"), "The menu has no screenshots", within: 5)
        chooseMenuItem("Recent screenshots")
        expect(tray, "The tray doesn't open")
        // The first time, the system says what the app gets to see.
        let ok = tray.buttons["OK"].firstMatch
        if ok.comes(within: 3) { ok.tap() }
        expect(shots.firstMatch, "There are no screenshots")
        shots.firstMatch.rest()
    }

    private func attached(_ count: Int) -> Bool {
        let remove = NSPredicate(format: "label BEGINSWITH 'Remove '")
        return until { app.buttons.matching(remove).count == count }
    }

    func testAttachesTheLatestScreenshots() throws {
        try take("home-light", "phone-light")
        try begin(in: .checkout)
        startWriting()
        let place = messageBox.frame
        switchThemOn()
        XCTAssertEqual(messageBox.frame, place, "The tray moves the box")
        XCTAssertLessThanOrEqual(tray.frame.maxY, place.minY, "The tray covers the box")
        XCTAssertEqual(add.label, "More")

        shots.element(boundBy: 0).tap()
        shots.element(boundBy: 1).tap()
        XCTAssertTrue(until { shots.element(boundBy: 1).isSelected }, "It isn't marked")
        XCTAssertEqual(messageBox.frame, place, "What's attached moves the tray")
        shots.element(boundBy: 0).tap()
        XCTAssertTrue(until { !shots.element(boundBy: 0).isSelected }, "It can't be taken back")

        let count = shots.count
        try take("phone-dark")
        XCTAssertTrue(until(within: 10) { shots.count > count }, "A new one doesn't turn up")

        tapBox()
        app.typeText("Look")
        XCTAssertTrue(tray.goes(), "The tray stays while one writes")
        XCTAssertEqual(message, "Look")
        XCTAssertTrue(attached(1), "Not just the other one is attached")
    }

    func testHasTheMenuBehindTheTray() throws {
        try take("home-light")
        try begin(in: .checkout)
        switchThemOn()
        add.tap()
        expect(menuItem("Photos"), "A second tap doesn't open the menu", within: 5)
        XCTAssertFalse(tray.exists, "The tray is under the menu")
        chooseMenuItem("Recent screenshots")
        add.rest()
        add.tap()
        expect(menuItem("Photos"), "Without the tray, a tap doesn't open the menu", within: 5)
        XCTAssertFalse(tray.exists, "It can't be switched off")
    }

    #if os(iOS)
        /// For a person to look at, if TEST_RUNNER_BB_PICTURES names a folder.
        func testShowsTheTray() throws {
            guard let folder = ProcessInfo.processInfo.environment["BB_PICTURES"] else {
                throw XCTSkip("There's no folder for the pictures.")
            }
            try take("phone-dark", "home-dark", "phone-light", "home-light", "phone-dark", "phone-light")
            for look in ["light", "dark"] {
                for isWriting in [false, true] {
                    try begin(in: .checkout, looking: look == "dark" ? ["dark"] : [])
                    if isWriting { startWriting() }
                    switchThemOn()
                    shots.element(boundBy: 1).tap()
                    RunLoop.current.run(until: .now + 1)
                    let name = "tray \(look)\(isWriting ? " keyboard" : "").png"
                    try XCUIScreen.main.screenshot().pngRepresentation.write(
                        to: URL(filePath: folder).appending(path: name))
                }
            }
        }
    #endif

    private func tapBox() { messageBox.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
}
