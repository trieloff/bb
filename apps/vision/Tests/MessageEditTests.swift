import Testing

@testable import BBVision

@MainActor
struct MessageEditTests {
    @Test func savesOnceHoweverOftenItsPressed() async {
        var saved: [String] = []
        let edit = MessageEdit("One") { text in
            saved.append(text)
            try? await Task.sleep(for: .milliseconds(20))
            return nil
        }
        edit.text = "Two"
        async let first = edit.finish()
        async let second = edit.finish()
        #expect(await [first, second].filter(\.self).count == 1)
        // The sheet is still on its way out.
        #expect(await !edit.finish())
        #expect(saved == ["Two"])
    }

    @Test func triesAgainAfterAFailure() async {
        var problem: String? = "The host is offline"
        let edit = MessageEdit("One") { _ in problem }
        #expect(await !edit.finish())
        #expect(edit.failure == "The host is offline" && !edit.isSaving)
        problem = nil
        #expect(await edit.finish())
        #expect(edit.failure == nil)
    }
}
