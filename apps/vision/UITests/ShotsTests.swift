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
        expect(menuItem("Screenshots"), "The menu has no screenshots", within: 5)
        chooseMenuItem("Screenshots")
        expect(tray, "The tray doesn't open")
        // Until one is chosen, the system says each time what the app gets to see.
        let ok = tray.buttons["OK"].firstMatch
        if ok.comes(within: 3) {
            let isGone = until(within: 10) {
                if ok.exists { ok.tap() }
                return ok.goes(within: 2)
            }
            XCTAssertTrue(isGone, "The system's notice can't be closed: the tray gets no touches")
        }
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

        try take("phone-dark")
        XCTAssertTrue(
            until(within: 10) { shots.element(boundBy: 2).isSelected }, "A new one doesn't turn up first")

        tapBox()
        app.typeText("Look")
        XCTAssertTrue(tray.goes(), "The tray stays while one writes")
        XCTAssertEqual(message, "Look")
        XCTAssertTrue(attached(1), "Not just the other one is attached")
    }

    func testHasTheMenuBehindTheTray() throws {
        try take("home-light")
        try begin()
        app.buttons["New thread"].firstMatch.tap()
        expect(app.buttons["project"].firstMatch, "It isn't a new thread")
        switchThemOn()
        let shot = shots.element(boundBy: 0)
        shot.tap()
        XCTAssertTrue(until { shot.isSelected }, "It isn't marked")
        add.tap()
        expect(menuItem("Photos"), "A second tap doesn't open the menu", within: 5)
        XCTAssertFalse(tray.exists, "The tray is under the menu")
        chooseMenuItem("Screenshots")
        add.rest()
        add.tap()
        expect(menuItem("Photos"), "Without the tray, a tap doesn't open the menu", within: 5)
        XCTAssertFalse(tray.exists, "It can't be switched off")
    }

    private func tapBox() { messageBox.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
}
