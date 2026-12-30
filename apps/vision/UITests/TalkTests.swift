import XCTest

/// Talks with bb in a pretend call; see stand-in-talk.mjs.
extension SmokeTests {
    private var talkButton: XCUIElement { app.buttons["Talk to DoubbleV"].firstMatch }
    private var openTalk: XCUIElement { app.buttons["open-talk"].firstMatch }
    /// Its line, or its sign in a message box that has a question unfolded.
    private var wayToTalk: XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier IN {'open-talk', 'pill-talk'}")).firstMatch
    }
    private var microphone: XCUIElement { app.buttons["talk-mute"].firstMatch }
    private var smaller: XCUIElement {
        app.buttons.matching(
            NSPredicate(format: "identifier == 'talk-small' OR label == 'Make small'")
        ).firstMatch
    }

    /// What only the full view has. On Apple Vision Pro that's the orb in the room, which has
    /// nothing to make it smaller.
    private var whole: XCUIElement {
        #if os(visionOS)
            app.buttons["talk-text"].firstMatch
        #else
            smaller
        #endif
    }

    private func said(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text))
            .firstMatch
    }

    private func beginTalk(having waiting: Waiting = .lists) throws {
        try begin(in: .toggle, having: waiting, talks: true)
        expect(talkButton, "The page's button to talk isn't in the bar")
        talkButton.tap()
        #if os(visionOS)
            // Whoever looks into the room while it opens never finds the orb's buttons in it.
            RunLoop.current.run(until: .now.addingTimeInterval(6))
        #endif
        XCTAssertTrue(talkButton.goes(), "The button stays during the talk")
        expect(whole, "The talk doesn't open")
    }

    private func openAll() {
        if wayToTalk.exists { wayToTalk.tap() }
        expect(whole, "The full view doesn't open")
    }

    private func write(_ text: String) {
        app.buttons.matching(
            NSPredicate(format: "identifier == 'talk-type' OR label == 'Type'")
        ).firstMatch.tap()
        let field = app.descendants(matching: .any)["talk-field"].firstMatch
        expect(field, "There's nothing to write in")
        #if os(visionOS)
            XCTAssertTrue(until { field.value(forKey: "hasKeyboardFocus") as? Bool == true }, "There's no keyboard")
        #endif
        app.typeText(text)
        #if os(iOS)
            // A new device explains its keyboard, over all that's near it.
            let tip = app.buttons["Continue"].firstMatch
            if tip.exists { tip.tap() }
        #endif
        let send = app.buttons["talk-send"].firstMatch
        send.rest()
        send.tap()
    }

    /// The next card comes in at the same moment, and moves it.
    private func undoAnswer() {
        let undo = app.buttons["undo-answer"].firstMatch
        undo.rest()
        undo.tap()
    }

    func testAnswersByVoiceAndTakesItBack() throws {
        try beginTalk()
        openAll()
        expect(said("Which colour should the new icon have?"), "The card isn't there")
        expect(app.buttons["answer-Teal"].firstMatch, "The answers aren't there")
        #if os(visionOS)
            // With all that was said, beside the orb.
            whole.tap()
            expect(said("this week"), "The price isn't there")
            whole.tap()
        #else
            expect(said("this week"), "The price isn't there")
        #endif

        write("Take Teal")
        expect(said("Teal, to Harbor"), "The answer isn't confirmed")
        app.buttons["Stop typing"].firstMatch.tap()
        expect(said("Key for the payment tests"), "The next card isn't there")
        XCTAssertTrue(try heard().contains("talk-teal"))
        undoAnswer()
        expect(said("Which colour should the new icon have?"), "The question doesn't return")
        XCTAssertTrue(try heard().contains("undo"))
    }

    /// The pretend call breaks off if the page ever leaves the window.
    func testKeepsTheTalkFromTabToTabAndInASheet() throws {
        try begin(at: "Work", talks: true)
        uncover()
        expect(talkButton, "A list has no button to talk")
        talkButton.tap()
        openAll()
        smaller.tap()
        expect(openTalk, "The talk broke off, or has no bar over the tabs")
        microphone.tap()
        XCTAssertTrue(until { microphone.label == "Unmute" }, "It isn't muted")
        choose(tab: "Inbox")
        expect(wayToTalk, "The bar didn't come along")
        openAll()
        expect(app.buttons["answer-Teal"].firstMatch, "The card isn't there")
        smaller.tap()

        app.buttons["New thread"].firstMatch.tap()
        let close = app.buttons["Close"].firstMatch
        expect(close, "The page for a new thread didn't open")
        #if os(iOS)
            close.rest()
            // Behind the sheet there's another one, unless a thread had the page.
            let bars = app.buttons.matching(identifier: "open-talk")
            var inSheet: XCUIElement?
            XCTAssertTrue(
                until {
                    inSheet = bars.allElementsBoundByIndex.last { $0.isHittable }
                    return inSheet != nil
                }, "The sheet has no bar")
            inSheet?.rest()
            inSheet?.tap()
            expect(app.buttons["answer-Teal"].firstMatch, "The talk doesn't open over the sheet")
            smaller.tap()
            expect(close, "The sheet is gone")
            close.rest()
        #endif
        close.tap()
        expect(wayToTalk, "The bar is gone after the sheet")
        let fold = app.buttons["fold"].firstMatch
        if fold.exists { fold.tap() }
        expect(openTalk, "There's no line for the talk")
        XCTAssertTrue(openTalk.label.contains("Harbor asks"), openTalk.label)
        microphone.press(forDuration: 1.2)
        XCTAssertTrue(openTalk.goes(), "Holding the microphone doesn't hang up")
    }
}
