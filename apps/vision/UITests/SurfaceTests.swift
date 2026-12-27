import XCTest

/// What agents describe in A2UI, drawn in the thread. Their samples are those of the unit tests.
extension SmokeTests {
    private var surface: XCUIElement {
        conversation.descendants(matching: .any).matching(identifier: "surface").firstMatch
    }

    private func part(_ label: String) -> XCUIElement {
        surface.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func large(_ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'large-picture' AND label == %@", title)
        ).firstMatch
    }

    private func openSurface(_ name: String) throws {
        try begin(in: .toggle, waitingWith: Pending(rows: [name]))
        expect(surface, "The surface doesn't show")
        surface.rest()
        try keepPicture("surface-\(name)")
    }

    /// For someone to look at, if TEST_RUNNER_BB_PICTURES names a folder.
    private func keepPicture(_ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["BB_PICTURES"] else { return }
        #if os(visionOS)
            // XCTest takes no pictures there. This is the time for `simctl io screenshot`.
            if !folder.isEmpty { RunLoop.current.run(until: .now + 4) }
        #else
            let device = UIDevice.current.userInterfaceIdiom == .pad ? "pad" : "phone"
            try app.screenshot().pngRepresentation.write(
                to: URL(filePath: folder).appending(path: "\(device)-\(name).png"))
        #endif
    }

    func testSendsAChoiceOnce() throws {
        try openSurface("options")
        let first = part("Take this")
        reach(first, in: conversation, down: false)
        first.tap()
        XCTAssertTrue(until { first.value as? String == "Sent" }, "It doesn't say that it was sent")
        XCTAssertFalse(first.isEnabled, "It can be sent again")
        try keepPicture("surface-options-sent")
        let heard = try heard()
        XCTAssertEqual(heard.components(separatedBy: #""surface":"choose""#).count, 2, heard)
        XCTAssertTrue(heard.contains(#""choice":"table""#), heard)
    }

    func testSendsWhatWasFilledIn() throws {
        try openSurface("form")
        let change = part("Change")
        reach(change, in: conversation, down: false)
        change.tap()
        XCTAssertTrue(until { change.isSelected }, "It isn't chosen")
        let send = part("Send choices")
        reach(send, in: conversation)
        send.tap()
        XCTAssertTrue(until { send.value as? String == "Sent" }, "It doesn't say that it was sent")
        try keepPicture("surface-form-sent")
        let heard = try heard()
        XCTAssertTrue(heard.contains(#""banner":["change"]"#), heard)
    }

    func testOpensAPictureOfASurface() throws {
        try openSurface("pages")
        let home = conversation.descendants(matching: .any).matching(identifier: "surface-picture").firstMatch
        expect(home, "The picture doesn't load")
        reach(home, in: conversation, down: false)
        home.rest()
        home.tap()
        let picture = large("The home page")
        expect(picture, "It doesn't open large", within: 10)
        picture.rest()
        try keepPicture("surface-picture-large")
        picture.swipeLeft()
        XCTAssertTrue(until { self.large("Before").isHittable }, "The others of the surface aren't with it")
        app.buttons["close-picture"].firstMatch.tap()
        XCTAssertTrue(app.buttons["close-picture"].firstMatch.goes(), "It stays large")
    }

    func testOpensASurfaceBesideTheThread() throws {
        layDown()
        try openSurface("measured")
        let row = conversation.buttons["surface-file"].firstMatch
        reach(row, in: conversation)
        expect(row, "Its file isn't there", within: 5)
        row.tap()
        let side = app.descendants(matching: .any)["right-sidebar"].firstMatch
        let inFile = side.descendants(matching: .any).matching(identifier: "surface").firstMatch
        expect(inFile, "It doesn't open beside the thread", within: 10)
        inFile.rest()
        try keepPicture("surface-file")
    }

    func testShowsLicences() throws {
        try begin()
        let settings = app.buttons["settings"].firstMatch
        expect(settings, "The list has no menu")
        settings.tap()
        expect(menuItem("Open source"), "The menu doesn't have it", within: 5)
        chooseMenuItem("Open source")
        let part = app.buttons["Fira Code"].firstMatch
        expect(part, "The list doesn't open", within: 5)
        part.rest()
        try keepPicture("open-source")
        part.tap()
        let words = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'SIL OPEN FONT LICENSE'")).firstMatch
        expect(words, "The licence doesn't show", within: 5)
        words.rest()
        try keepPicture("open-source-licence")
    }
}
