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

    private func said(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text))
            .firstMatch
    }

    private func beginTalk(having waiting: Waiting = .lists) throws {
        try begin(in: .toggle, having: waiting, talks: true)
        expect(talkButton, "The page's button to talk isn't in the bar")
        talkButton.tap()
        XCTAssertTrue(talkButton.goes(), "The button stays during the talk")
        #if !os(visionOS)
            expect(openTalk, "There's no bar for the talk")
        #endif
    }

    private func openAll() {
        if wayToTalk.exists { wayToTalk.tap() }
        expect(smaller, "The full view doesn't open")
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
        expect(said("this week"), "The price isn't there")

        write("Take Teal")
        expect(said("Teal, to Harbor"), "The answer isn't confirmed")
        app.buttons["Stop typing"].firstMatch.tap()
        expect(said("Key for the payment tests"), "The next card isn't there")
        XCTAssertTrue(try heard().contains("talk-teal"))
        undoAnswer()
        expect(said("Which colour should the new icon have?"), "The question doesn't return")
        XCTAssertTrue(try heard().contains("undo"))
    }

    func testAnswersOnTheCardDuringATalk() throws {
        try beginTalk()
        openAll()
        let teal = app.buttons["answer-Teal"].firstMatch
        expect(teal, "The answers aren't there")
        teal.tap()
        expect(said("Teal is on its way"), "The voice wasn't told")
        XCTAssertTrue(try heard().contains("\"talk-teal\""))
        undoAnswer()
        expect(said("You took back"), "The voice wasn't told that it's undone")
    }

    /// One of them is an SVG. The pretend call breaks off if a picture takes the page out of
    /// its window.
    func testShowsWhatAQuestionIsAboutDuringATalk() throws {
        try beginTalk(having: .pictures)
        openAll()
        let picture = app.buttons["Picture 1 of 2"].firstMatch
        let teal = app.buttons["answer-Teal"].firstMatch
        XCTAssertTrue(
            until(within: 15) { picture.exists && picture.isEnabled },
            "The drawing doesn't show\n\(app.debugDescription)")
        XCTAssertTrue(
            until { picture.isHittable && teal.isHittable && picture.frame.maxY <= teal.frame.minY },
            "They aren't both in view: \(picture.frame), \(teal.frame)")
        try keepPicture("question-talk")
        picture.tap()
        let large = app.descendants(matching: .any)["large-picture"].firstMatch
        expect(large, "It doesn't open")
        app.buttons["close-picture"].firstMatch.tap()
        XCTAssertTrue(large.goes(), "It doesn't close")
        teal.rest()
        teal.tap()
        expect(said("Teal is on its way"), "The talk broke off")
    }

    func testEntersAKeyDuringATalk() throws {
        try beginTalk()
        try change(.checkout, to: Pending(asks: ["secrets"]))
        openAll()
        write("Take Teal")
        expect(said("Next, Cedar needs a key"), "The voice doesn't go on")
        app.buttons["Stop typing"].firstMatch.tap()
        let enter = app.buttons["answer-secret"].firstMatch
        expect(enter, "The card doesn't offer to enter the key")
        enter.tap()
        expect(app.secureTextFields.firstMatch, "The form doesn't open")
    }

    /// The bar stays while the person moves around.
    func testKeepsTheTalkInABar() throws {
        try beginTalk()
        openAll()
        smaller.tap()
        expect(openTalk, "The bar doesn't return")
        XCTAssertTrue(openTalk.label.contains("Harbor asks"), openTalk.label)
        microphone.tap()
        XCTAssertTrue(until { microphone.label == "Unmute" }, "It isn't muted")
        #if os(iOS)
            if UIDevice.current.userInterfaceIdiom == .pad {
                listed("Write onboarding docs").tap()
                XCTAssertTrue(until { threadTitle.label == "Write onboarding docs" }, "The thread didn't open")
                expect(wayToTalk, "The bar didn't come along")
            }
        #endif
        microphone.press(forDuration: 1.2)
        expect(talkButton, "Holding the microphone doesn't hang up")
        XCTAssertTrue(openTalk.goes(), "The bar stays")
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

    func testSaysWhyATalkBrokeOff() throws {
        try beginTalk()
        openAll()
        write("Break off")
        expect(said("The key for the voice isn’t valid any more."), "It doesn't say why")
        XCTAssertTrue(app.buttons["Settings"].firstMatch.exists)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(said("The key for the voice").goes(), "The reason stays")
    }
}
