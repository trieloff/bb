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

    /// Clear of the message box, too, which lies over the thread. A tap would go to that.
    private func bring(_ element: XCUIElement) {
        reach(element, in: conversation, down: false)
        let box = app.descendants(matching: .any)["box"].firstMatch
        for _ in 0..<6 where element.frame.maxY > box.frame.minY - 8 { scroll(conversation) }
        element.rest()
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

    func testSendsWhatWasFilledIn() throws {
        try openSurface("form")
        let change = part("Change")
        reach(change, in: conversation, down: false)
        change.tap()
        XCTAssertTrue(until { change.isSelected }, "It isn't chosen")
        let send = part("Send choices")
        bring(send)
        send.tap()
        XCTAssertTrue(until { send.value as? String == "Sent" }, "It doesn't say that it was sent")
        try keepPicture("surface-form-sent")
        let heard = try heard()
        XCTAssertTrue(heard.contains(#""banner":["change"]"#), heard)
    }
}
