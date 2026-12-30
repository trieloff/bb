import XCTest

/// The picture over a thread, and what it opens to.
extension SmokeTests {
    private var picture: XCUIElement {
        app.descendants(matching: .any).matching(.init(format: "label ENDSWITH ' pictures'")).firstMatch
    }

    /// From the list, by when the covers are there.
    private func open(_ thread: DemoThread) throws {
        try begin()
        listed(thread.title).tap()
        expect(messageBox, "The thread didn't open")
        messageBox.rest()
    }

    func testOpensAndClosesTheHeaderOverAThread() throws {
        try open(.toggle)
        let message = conversation.staticTexts.firstMatch
        expect(message, "There are no messages")
        message.rest()
        let (words, box) = (message.frame, messageBox.frame)

        openHeader()
        expect(picture, "It has no pictures", within: 5)
        XCTAssertTrue(app.staticTexts["thread-facts"].firstMatch.label.contains("14 pictures"))
        app.buttons["Picture 3"].firstMatch.tap()
        let close = app.buttons["close-picture"].firstMatch
        expect(close, "It doesn't open large", within: 5)
        let count = app.navigationBars.staticTexts.matching(.init(format: "label BEGINSWITH '3 of '")).firstMatch
        XCTAssertTrue(count.exists, "It's another one")
        close.tap()
        XCTAssertTrue(close.goes(), "It stays open")
        XCTAssertTrue(threadHeader.exists, "The header went as well")
        closeHeader()
        expect(message, "The messages don't come back", within: 5)
        XCTAssertEqual(message.frame, words, "The text moved")
        XCTAssertEqual(messageBox.frame, box, "The message box moved")

        openHeader()
        threadHeader.swipeUp()
        XCTAssertTrue(threadHeader.goes(), "It doesn't go up")
    }

    /// A thread becomes one from its menu. Its water is the edge of the band, and never lies over what's first.
    func testShowsACoordinatorsWater() throws {
        try begin()
        choose("Coordinator", for: DemoThread.checkout.title)
        choose(tab: "Projects")
        expect(thread(DemoThread.checkout.title), "It isn't a coordinator")
        thread(DemoThread.checkout.title).tap()
        expect(messageBox, "The thread didn't open")
        let message = conversation.staticTexts.firstMatch
        expect(message, "There are no messages")
        let water = app.descendants(matching: .any)
            .matching(.init(format: "label CONTAINS ' open, '")).firstMatch
        expect(water, "There's no water under the band", within: 5)
        messageBox.rest()
        XCTAssertGreaterThan(message.frame.minY, water.frame.maxY - 2, "It lies over the text")
        openHeader()
        expect(app.descendants(matching: .any)["header-water"].firstMatch, "The header has no water")
        let snooze = app.buttons.matching(.init(format: "label BEGINSWITH 'Snooze'")).firstMatch
        XCTAssertTrue(snooze.exists, "It can't be snoozed")
    }

    #if os(iOS)
        /// Over a picture they're white. Once there's none, or the device turns light, they
        /// aren't, whoever put them there.
        func testKeepsTheBarsSignsLegible() throws {
            XCUIDevice.shared.appearance = .dark
            defer { XCUIDevice.shared.appearance = .light }
            try open(.toggle)
            let back = app.buttons["BackButton"].firstMatch
            if back.exists { back.tap() }
            listed(DemoThread.search.title).tap()
            XCTAssertTrue(
                until { messageBox.exists && messageBox.label.contains(DemoThread.search.title) },
                "The thread without pictures didn't open")
            uncover()
            // The button to talk has the app's icon, in its own colours.
            let signs = ["thread-title", "details", "Show Sidebar", "New thread"]
                .map { app.buttons[$0].firstMatch }.filter(\.isHittable)
            XCTAssertGreaterThan(signs.count, 1, "The bar is empty")
            for look in [XCUIDevice.Appearance.light, .dark, .light] {
                XCUIDevice.shared.appearance = look
                for sign in signs {
                    XCTAssertTrue(
                        until { shows(sign, isDark: look == .light) },
                        "“\(sign.label)” isn't legible in the \(look == .light ? "light" : "dark")")
                }
            }
        }

        /// Whether some of it is as dark, or as light, as words are.
        private func shows(_ sign: XCUIElement, isDark: Bool) -> Bool {
            guard let picture = sign.screenshot().image.cgImage else { return false }
            let (width, height) = (picture.width, picture.height)
            var greys = [UInt8](repeating: 0, count: width * height)
            greys.withUnsafeMutableBytes { greys in
                CGContext(
                    data: greys.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                )?.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            return greys.count { isDark ? $0 < 50 : $0 > 215 } * 200 > greys.count
        }
    #endif
}
