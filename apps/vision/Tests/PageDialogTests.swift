import Foundation
import Testing

@testable import BBVision

@MainActor
struct PageDialogTests {
    private func dialog(_ id: String = "d1", items: String = "[]", isBusy: Bool = false) throws
        -> PageDialog
    {
        let json = """
            {"id": "\(id)", "title": "Delete thread?", "message": "It can't be undone.",
             "items": \(items),
             "actions": [
               {"kind": "button", "id": "no", "title": "Cancel"},
               {"kind": "button", "id": "yes", "title": "Delete thread", "isDestructive": true,
                "isDisabled": \(isBusy)}]}
            """
        return try JSONDecoder().decode(PageDialog.self, from: Data(json.utf8))
    }

    private final class Calls { var made: [String] = [] }

    private func dialogs() -> (PageDialogs, Calls) {
        let dialogs = PageDialogs()
        let calls = Calls()
        dialogs.page = { function, arguments in
            calls.made.append("\(function) \(arguments.first ?? "")")
        }
        return (dialogs, calls)
    }

    @Test func answersAnAlertOnce() throws {
        let (dialogs, calls) = dialogs()
        let asked = try dialog()
        dialogs.receive(asked)
        #expect(dialogs.alert == asked && dialogs.sheet == nil)
        #expect(asked.label(of: try #require(asked.main)) == "Delete")

        dialogs.answer(try #require(asked.main), writing: "", in: nil)
        dialogs.answer(try #require(asked.main), writing: "", in: nil)
        #expect(dialogs.alert == nil)
        // SwiftUI also says that the alert went away.
        dialogs.dismiss(asked)
        #expect(calls.made == ["press yes"])

        // The page is busy with it, which is no reason to ask again.
        dialogs.receive(try dialog(isBusy: true))
        #expect(dialogs.alert == nil && dialogs.sheet == nil)
        dialogs.receive(nil)
        dialogs.receive(try dialog("d2"))
        #expect(dialogs.alert?.id == "d2")
    }

    @Test func asksAgainWhenThePageHasSomethingAgainstIt() throws {
        let (dialogs, _) = dialogs()
        let asked = try dialog()
        dialogs.receive(asked)
        dialogs.answer(try #require(asked.main), writing: "", in: nil)
        dialogs.receive(
            try dialog(
                items: #"[{"kind": "words", "id": "w", "title": "No.", "isError": true}]"#))
        #expect(dialogs.alert?.words == "It can't be undone.\nNo.")
    }

    @Test func putsMoreThanANameInASheet() throws {
        let (dialogs, calls) = dialogs()
        let asked = try dialog(
            items: """
                [{"kind": "text", "id": "a", "title": "Name", "input": "text"},
                 {"kind": "toggle", "id": "b", "title": "Keep", "isOn": true}]
                """)
        dialogs.receive(asked)
        #expect(dialogs.alert == nil && dialogs.sheet == asked)
        dialogs.dismiss(asked)
        #expect(dialogs.sheet == nil)
        #expect(calls.made == ["dismiss d1"])
    }
}
