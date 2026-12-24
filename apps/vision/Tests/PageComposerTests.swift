import Foundation
import Testing

@testable import BBVision

/// What the app's message box makes of what composer.js reports.
@MainActor
struct PageComposerTests {
    private let composer = PageComposer()

    private func state(
        isCompact: Bool = true, isCovered: Bool = false, isFocused: Bool = false,
        isLeft: Bool = false, submit: String = "send"
    ) throws -> PageComposer.State {
        func control(_ kind: String) -> [String: Any] {
            [
                "id": kind, "kind": kind, "title": kind, "isOn": false, "isMenu": true,
                "isDisabled": false,
                "opensPanel": kind == "other",
            ]
        }
        let json: [String: Any] = [
            "frame": ["x": 16, "y": 500, "width": 370, "height": 94, "viewport": 610],
            "placeholder": "Ask anything", "isCollapsed": false, "isCompact": isCompact,
            "isCovered": isCovered, "isFocused": isFocused, "isLeft": isLeft,
            "isSuggesting": false, "isLocked": false, "isDisabled": false,
            "controls": [control("add"), control("other")], "submit": control(submit),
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
