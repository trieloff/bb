#if os(iOS)
    import XCTest

    /// The Live Activity where iOS shows it, with the samples of stand-in-queue.mjs.
    extension SmokeTests {
        private var system: XCUIApplication {
            XCUIApplication(bundleIdentifier: "com.apple.springboard")
        }

        private func onSystem(_ text: String) -> XCUIElement {
            system.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }

        /// There's no public way to press the button at the side.
        private func pressSideButton() {
            XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        }

        private func keepPicture(_ name: String) {
            let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            picture.name = name
            picture.lifetime = .keepAlways
            add(picture)
        }

        private func expectOnSystem(_ text: String, _ place: String, within seconds: Double = 10) {
            let isThere = onSystem(text).comes(within: seconds)
            RunLoop.current.run(until: .now + 0.7)
            keepPicture(place)
            XCTAssertTrue(isThere, "\(place) doesn't say \(text)\n\(system.debugDescription)")
        }

        func testAnswersFromTheLockScreen() throws {
            guard UIDevice.current.userInterfaceIdiom == .phone else {
                throw XCTSkip("It's laid out for an iPhone, with a Dynamic Island.")
            }
            try begin(at: "Inbox", having: .queue, hasLiveActivity: true)
            expect(app.descendants(matching: .any)["card"].firstMatch, "Nothing waits", within: 8)
            defer { quit() }

            XCUIDevice.shared.press(.home)
            RunLoop.current.run(until: .now + 4)
            keepPicture("Dynamic Island")
            system.coordinate(withNormalizedOffset: .zero).withOffset(.init(dx: 201, dy: 32))
                .press(forDuration: 1.2)
            expectOnSystem("Orchard is stuck", "Dynamic Island held open")
            XCUIDevice.shared.press(.home)
            RunLoop.current.run(until: .now + 1)
            pressSideButton()
            RunLoop.current.run(until: .now + 1)
            pressSideButton()
            RunLoop.current.run(until: .now + 1)
            XCTAssertTrue(onSystem("Orchard is stuck").comes(within: 10), system.debugDescription)
            // iOS asks the first time, and its buttons do nothing until then.
            let allow = system.buttons["Allow"].firstMatch
            if allow.comes(within: 3) { allow.tap() }
            RunLoop.current.run(until: .now + 3)
            expectOnSystem("Orchard is stuck", "Lock Screen")

            let ask = system.buttons["Ask Orchard"].firstMatch
            XCTAssertTrue(ask.comes(), system.debugDescription)
            ask.tap()
            expectOnSystem("Undo", "Answered")
            XCTAssertTrue(try until { try heard().contains(#""action":"ask""#) }, (try? heard()) ?? "")
            expectOnSystem("Harbor asks", "Next card")

            system.buttons["Teal"].firstMatch.tap()
            let undo = system.buttons["Undo"].firstMatch
            XCTAssertTrue(undo.comes(), system.debugDescription)
            undo.tap()
            XCTAssertTrue(try until { try heard().contains(#""undone":"#) }, (try? heard()) ?? "")
            expectOnSystem("Harbor asks", "Taken back")
        }
    }
#endif
