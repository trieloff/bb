import Foundation
import Testing

@testable import BBVision

/// What the app's message box makes of what composer.js reports.
@MainActor
struct PageComposerTests {
    private let composer = PageComposer()

    private func state(
        isCompact: Bool = true, isCovered: Bool = false, isFocused: Bool = false,
        isLeft: Bool = false, isAway: Bool = false, path: String = "/threads/harbor",
        submit: String = "send", mode: String? = nil
    ) throws -> PageComposer.State {
        func control(_ kind: String) -> [String: Any] {
            [
                "id": kind, "kind": kind, "title": kind, "isOn": false, "isMenu": true,
                "isDisabled": false,
                "opensPanel": kind == "other",
            ]
        }
        var button = control(submit)
        button["mode"] = mode
        let json: [String: Any] = [
            "path": path, "isAway": isAway,
            "frame": ["x": 16, "y": 500, "width": 370, "height": 94, "viewport": 610],
            "placeholder": "Ask anything", "isCollapsed": false, "isCompact": isCompact,
            "isCovered": isCovered, "isFocused": isFocused, "isLeft": isLeft,
            "isSuggesting": false, "isLocked": false, "isDisabled": false,
            "controls": [control("add"), control("other")], "submit": button,
            "notices": [[String: Any]](), "suggestions": NSNull(),
            "attachments": [Any](), "attachmentCount": 0,
        ]
        return try JSONDecoder().decode(
            PageComposer.State.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// The functions of the page the box calls while `action` runs.
    private func calls(_ action: () throws -> Void) rethrows -> [String] {
        var calls: [String] = []
        composer.page = { function, _ in calls.append(function) }
        try action()
        return calls
    }

    @Test func letsGoOfTheKeyboardForWhatNeedsTheRoom() throws {
        composer.receive(try state())
        composer.began()
        let before = composer.focusRequest.count

        composer.press(composer.controls[0], at: .zero)
        #expect(composer.focusRequest.count == before, "A menu leaves the keyboard")
        composer.press(composer.controls[1], at: .zero)
        #expect(composer.focusRequest == .init(isFocused: false, count: before + 1))
        composer.receive(try state(isLeft: true))
        #expect(composer.focusRequest.count == before + 2, "The person went elsewhere")
        composer.receive(try state(isCovered: true))
        #expect(composer.focusRequest.count == before + 3)
    }

    @Test func keepsTheKeyboardWhenThePageTellsLateThatItWasLeft() throws {
        var touch = ContinuousClock.now
        composer.lastTouch = { touch }
        composer.receive(try state())
        composer.began()
        touch = .now
        composer.ended()
        composer.began()
        let before = composer.focusRequest.count

        composer.receive(try state(isLeft: true))
        #expect(composer.focusRequest.count == before, "The person is back already")

        composer.receive(try state())
        touch = .now
        composer.receive(try state(isLeft: true))
        #expect(composer.focusRequest == .init(isFocused: false, count: before + 1))
    }

    @Test func staysWithWhoeverIsBackInTheBox() throws {
        composer.receive(try state())
        composer.began()
        composer.requestFocus(false)
        #expect(composer.isLeaving)
        composer.ended()
        composer.began()
        #expect(!composer.isLeaving, "The request was for the time before")
        composer.requestFocus(false)
        #expect(composer.isLeaving)
    }

    @Test func takesTheKeyboardOnlyAfterAButton() throws {
        composer.receive(try state())
        composer.receive(try state(isFocused: true))
        #expect(composer.focusRequest.count == 0, "The page starts out focused by itself")
        composer.receive(try state())
        composer.press("add")
        composer.receive(try state(isFocused: true))
        #expect(composer.focusRequest.isFocused)
    }

    @Test func aNewBoxGoesOnWithWhatWasWritten() throws {
        composer.receive(PageComposer.Draft(version: 3, parts: [.text("One")], from: 3, to: 3))
        #expect(composer.written?.parts == [.text("One")])
        composer.edit([.text("One two")], from: 7, to: 7)
        #expect(composer.written == .init(version: 3, parts: [.text("One two")], from: 7, to: 7))
        #expect(composer.draft.parts == [.text("One")], "The box that wrote it has it already")
    }

    @Test func sendsOrStops() throws {
        composer.receive(try state(submit: "stop"))
        #expect(calls { composer.submit() } == ["press"])
        composer.edit([.text("  \n")], from: 3, to: 3)
        #expect(calls { composer.submit() } == ["press"], "Blanks are nothing to send")
        composer.edit([.mention(json: "{}", label: "@a")], from: 1, to: 1)
        #expect(calls { composer.submit() } == ["submit"])
    }

    @Test func saysHowAMessageGoesOutWhileTheAgentWorks() async throws {
        var sent: [Bool?] = []
        composer.page = { function, arguments in
            if function == "submit" { sent.append(arguments.first as? Bool) }
        }
        composer.receive(try state(submit: "stop"))
        #expect(composer.mode == nil)
        composer.edit([.text("Check the empty cart")], from: 20, to: 20)
        composer.receive(try state(mode: "queue"))
        #expect(composer.mode == .queue)
        composer.submit()
        composer.choose(.steer)
        #expect(composer.mode == .steer)
        composer.submit()
        // It stays that way for as long as the agent works.
        composer.receive(try state(submit: "stop"))
        #expect(composer.mode == .steer)
        composer.choose(.queue)
        #expect(composer.steer())
        #expect(sent == [false, true, true])

        composer.choose(.later)
        #expect(composer.isScheduling && composer.mode == .later)
        var asked: [String] = []
        composer.ask = { function, arguments in
            asked = [function] + arguments.compactMap { $0 as? String }
            return "Too late"
        }
        let date = try #require(
            Calendar.current.date(
                from: DateComponents(year: 2031, month: 3, day: 7, hour: 9, minute: 5)))
        #expect(await composer.send(at: date) == "Too late")
        #expect(asked == ["sendLater", "2031-03-07", "09:05"])
        #expect(composer.isScheduling, "What went wrong has to be said somewhere")
        composer.ask = { _, _ in nil }
        #expect(await composer.send(at: date) == nil)
        #expect(!composer.isScheduling && composer.mode == .queue)

        // The next message goes out as usual.
        composer.edit([], from: 0, to: 0)
        composer.edit([.text("And the full one")], from: 16, to: 16)
        #expect(composer.mode == .queue)
        composer.choose(.steer)
        composer.receive(.init(version: 9, parts: [], from: 0, to: 0))
        composer.receive(.init(version: 10, parts: [.text("Thanks")], from: 6, to: 6))
        #expect(composer.mode == .queue)

        // Nothing runs, so there's nothing to choose.
        composer.receive(try state())
        #expect(composer.mode == nil)
        #expect(!composer.steer())
    }

    @Test func leavesWhatWasWrittenWithItsThread() throws {
        composer.receive(try state())
        composer.receive(PageComposer.Draft(version: 3, parts: [.text("Hi")], from: 2, to: 2))
        composer.began()
        let before = composer.focusRequest.count
        composer.receive(try state(isAway: true))
        #expect(composer.state != nil, "The box stays where it is")
        #expect(!composer.hasText && composer.draft.parts.isEmpty)
        #expect(composer.focusRequest == .init(isFocused: false, count: before + 1))
        #expect(calls { composer.submit() } == [])
        composer.receive(PageComposer.Draft(version: 4, parts: [.text("Yo")], from: 2, to: 2))
        composer.receive(try state(path: "/threads/cedar"))
        #expect(composer.draft.parts == [.text("Yo")])
    }

    @Test func leavesAQuoteToWhoeverWritesIt() throws {
        func receive(_ text: String) {
            composer.receive(
                PageComposer.Draft(
                    version: 1, parts: [.text(text)], from: text.count, to: text.count))
        }
        composer.receive(try state())
        composer.began()
        receive("> ")
        #expect(composer.quotes.isEmpty && composer.draft.parts == [.text("> ")])
        receive("> Teal")
        #expect(composer.quotes.isEmpty && composer.draft.parts == [.text("> Teal")])
        composer.ended()
        receive("> Teal")
        #expect(composer.quotes.map(\.text) == ["Teal"] && composer.draft.parts.isEmpty)
    }

    @Test func keepsQuotesApartFromTheText() throws {
        var edits: [[String: Any]] = []
        composer.page = { function, arguments in
            if function == "edit", let edit = arguments.first as? [String: Any] {
                edits.append(edit)
            }
        }
        func text(_ edit: [String: Any]?) -> String? {
            (edit?["parts"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined()
        }
        composer.receive(
            PageComposer.Draft(
                version: 1, parts: [.text("> Teal stays\n> bright\n\n\n> Pine is weak\n\n")], from: 40,
                to: 40))
        #expect(composer.quotes.map(\.text) == ["Teal stays\nbright", "Pine is weak"])
        #expect(composer.draft.parts.isEmpty && composer.draft.from == 0)
        #expect(composer.hasText)

        composer.edit([.text("Why?")], from: 4, to: 4)
        #expect(text(edits.last) == "> Teal stays\n> bright\n\n\n> Pine is weak\n\nWhy?")
        #expect(edits.last?["from"] as? Int == 44)
        composer.remove(composer.quotes[0])
        #expect(text(edits.last) == "> Pine is weak\n\nWhy?")
        #expect(edits.last?["from"] as? Int == 20)
        composer.remove(composer.quotes[0])
        #expect(text(edits.last) == "Why?")
        #expect(composer.quotes.isEmpty)

        // Below other words it's about those, and stays with them.
        let below: [PageComposer.Part] = [.text("See\n> this")]
        composer.receive(PageComposer.Draft(version: 2, parts: below, from: 0, to: 0))
        #expect(composer.quotes.isEmpty && composer.draft.parts == below)

        // With nothing after it, what's written next needs a line of its own.
        composer.receive(
            PageComposer.Draft(
                version: 3, parts: [.text("> Ask "), .mention(json: "{}", label: "@cedar")],
                from: 7, to: 7))
        #expect(composer.quotes.map(\.text) == ["Ask @cedar"])
        composer.edit([.text("Now")], from: 3, to: 3)
        #expect(text(edits.last) == "> Ask \n\nNow")
    }

    #if os(iOS)
        @Test func leavesKeysThatAreNotAboutTextToThePage() throws {
            let view = ComposerTextView()
            view.composer = composer
            view.show([.text("One\nTwo")], from: 2, to: 2)
            composer.receive(try state())
            var sent: [String] = []
            composer.page = { function, arguments in
                let key = arguments.first as? String
                let modifiers = arguments.last as? [String: Bool] ?? [:]
                let held = modifiers.filter(\.value).keys.sorted()
                sent.append(([function, key].compactMap { $0 } + held).joined(separator: " "))
            }

            composer.edit([.text("One")], from: 3, to: 3)
            sent = []
            #expect(view.passOn(.keyboardReturnOrEnter, modifiers: [], character: "\r"))
            #expect(view.passOn(.keyboardReturnOrEnter, modifiers: .command, character: "\r"))
            #expect(view.passOn(.keyboardK, modifiers: .command, character: "k"))
            #expect(view.passOn(.keyboardO, modifiers: [.command, .shift], character: "O"))
            #expect(
                sent == ["submit", "key Enter metaKey", "key k metaKey", "key o metaKey shiftKey"])

            #expect(!view.passOn(.keyboardReturnOrEnter, modifiers: .shift, character: "\r"))
            #expect(!view.passOn(.keyboardC, modifiers: .command, character: "c"))
            #expect(!view.passOn(.keyboardK, modifiers: [], character: "k"))
            #expect(!view.passOn(.keyboardUpArrow, modifiers: [], character: ""))
            view.selectedRange = NSRange(location: 0, length: 0)
            #expect(view.passOn(.keyboardUpArrow, modifiers: [], character: ""))
            #expect(sent.count == 5)
        }
    #endif

    @Test func forgetsAPageThatIsGone() throws {
        composer.receive(try state())
        composer.receive(PageComposer.Draft(version: 3, parts: [.text("Hi")], from: 2, to: 2))
        composer.hear(0.4)
        #expect(composer.hasText)
        composer.clear()
        #expect(composer.state == nil)
        #expect(composer.controls.isEmpty)
        #expect(composer.levels.isEmpty)
    }
}
