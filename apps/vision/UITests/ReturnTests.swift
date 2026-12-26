import XCTest

/// Coming back to the app after a long time, when the system has ended its page.
extension SmokeTests {
    #if os(iOS)
        func testComesBackAfterALongTime() throws {
            try begin(at: "Active", inACrowd: true, losingItsPage: true)
            expect(thread("Weekly numbers"), "The list didn't load")
            try beAway { _ = try ask("crowd/off", Data()) }
            XCTAssertTrue(
                until(within: 15) { !thread("Weekly numbers").exists }, "The list stays as it was")
            choose(tab: "Search")
            listed(DemoThread.toggle.title).tap()
            expect(messageBox, "The thread doesn't open")
            try beAway { try change(.toggle, to: Pending(rows: ["mail", "news"])) }
            let mail = conversation.descendants(matching: .any).matching(identifier: "mail").firstMatch
            expect(mail, "What came meanwhile isn't there")
        }

        private func beAway(while change: () throws -> Void) throws {
            // The simulator's iPhone Duo doesn't take the Home button.
            XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
            XCTAssertTrue(until(within: 10) { app.state != .runningForeground }, "It doesn't go away")
            RunLoop.current.run(until: .now.addingTimeInterval(1))
            try change()
            app.activate()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "It quit")
        }
    #endif
}
