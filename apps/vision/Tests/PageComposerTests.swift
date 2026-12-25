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
            "attachments": [Any](),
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
        composer.ended()
        composer.began()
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

    @Test func sendsAnotherWayOnce() async throws {
        var sent: [Bool?] = []
        composer.page = { function, arguments in
            if function == "submit" { sent.append(arguments.first as? Bool) }
        }
        composer.receive(try state(submit: "stop"))
        #expect(composer.mode == nil)
        composer.send(as: .steer)
        #expect(sent.isEmpty, "There's nothing to send")
        composer.edit([.text("Check the empty cart")], from: 20, to: 20)
        composer.receive(try state(mode: "queue"))
        #expect(composer.mode == .queue)
        composer.submit()
        composer.send(as: .steer)
        #expect(composer.mode == .queue, "It was only for that one")
        composer.send(as: .queue)
        #expect(composer.steer())
        #expect(sent == [false, true, false, true])

        composer.send(as: .later)
        #expect(composer.isScheduling && sent.count == 4)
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
        #expect(!composer.isScheduling)

        // Nothing runs, so there's nothing to choose.
        composer.receive(try state())
        #expect(composer.mode == nil)
        #expect(!composer.steer())
    }

    @Test func givesTheKeyboardBackToWhoeverWasWriting() throws {
        let gone = PageComposer.FocusRequest(isFocused: false, count: 1)
        let back = PageComposer.FocusRequest(isFocused: true, count: 2)
        composer.receive(try state())
        composer.follow(.choices, isOpen: true)
        composer.follow(.choices, isOpen: false)
        #expect(composer.focusRequest.count == 0, "Nobody was writing")

        composer.began()
        composer.interrupt()
        composer.ended()
        #expect(composer.focusRequest == gone)
        composer.receive(try state())
        #expect(composer.focusRequest == gone, "It's about to open")
        composer.follow(.choices, isOpen: true)
        composer.receive(try state())
        #expect(composer.focusRequest == gone)
        composer.receive(try state(isCovered: true))
        composer.follow(.choices, isOpen: false)
        #expect(composer.focusRequest == gone, "The page still has something there")
        composer.receive(try state())
        #expect(composer.focusRequest == back)

        composer.began()
        composer.interrupt()
        composer.ended()
        composer.receive(try state(isAway: true))
        let left = composer.focusRequest
        composer.follow(.choices, isOpen: true)
        composer.follow(.choices, isOpen: false)
        composer.receive(try state(path: "/threads/cedar"))
        #expect(composer.focusRequest == left, "Another thread is another matter")
    }

    @Test func keepsTheKeyboardAfterSending() throws {
        composer.receive(try state(isCompact: true))
        composer.began()
        composer.edit([.text("And test it")], from: 11, to: 11)
        #expect(calls { composer.submit() } == ["submit"])
        #expect(composer.focusRequest.count == 0)
    }

    @Test func knowsWhichMessagesWait() throws {
        #expect(!composer.queues([false]) && !composer.queues([true]), "Nothing runs")
        composer.receive(try state(mode: "queue"))
        #expect(composer.queues([false]) && !composer.queues([true]))
        composer.receive(try state(mode: "steer"))
        #expect(!composer.queues([false]) && composer.queues([true]))
    }

    @Test func handsOverALongFileInPieces() throws {
        var pieces = Data()
        var file: [String] = []
        composer.page = { function, arguments in
            let words = arguments.compactMap { $0 as? String }
            if function == "addPiece" { pieces += Data(base64Encoded: words[1]) ?? Data() }
            if function == "attach" { file = words }
        }
        let data = Data((0..<4_000_001).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        composer.attach(.init(name: "Screen.mov", type: "video/quicktime", data: data))
        #expect(pieces == data)
        #expect(file.dropFirst() == ["Screen.mov", "video/quicktime"])
    }

    @Test func attachesOnlyToTheThreadItWasChosenFor() async throws {
        composer.receive(try state())
        var attached: [String] = []
        composer.page = { function, arguments in
            if function == "attach", let name = arguments[1] as? String { attached.append(name) }
        }
        func choose() -> Task<Void, Never>? {
            let provider = NSItemProvider(
                item: Data("Hi".utf8) as NSData, typeIdentifier: "public.plain-text")
            provider.suggestedName = "Notes"
            return composer.attach([provider])
        }
        await choose()?.value
        #expect(attached == ["Notes.txt"] && composer.incoming.isEmpty)
        let late = choose()
        #expect(composer.incoming.map(\.name) == ["Notes.txt"])
        composer.receive(try state(isAway: true))
        await late?.value
        #expect(attached == ["Notes.txt"] && composer.problem == nil)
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
            composer.edit([], from: 0, to: 0)
            sent.removeLast()
            composer.receive(try state(submit: "stop"))
            #expect(view.passOn(.keyboardReturnOrEnter, modifiers: [], character: "\r"))
            #expect(sent.count == 2, "Return stopped the agent")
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
        #expect(composer.hasText)
        composer.clear()
        #expect(composer.state == nil)
        #expect(composer.controls.isEmpty)
    }
}
