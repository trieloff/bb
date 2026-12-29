import XCTest

/// With a connection that's slow or gone, or a page of bb's that doesn't load.
extension SmokeTests {
    private func reads(of thread: DemoThread) -> String { "/threads/\(thread.id)($|/timeline)" }

    /// It's empty until the server answers, and then it's there by itself. The server fails from
    /// the start: a list beside the thread has it read ahead, and what's been read stays.
    func testOpensAThreadOnceTheServerAnswers() throws {
        try begin(failing: [Failure(path: reads(of: .toggle), status: 500)])
        listed(DemoThread.toggle.title).tap()
        expectThread(DemoThread.toggle.title, "It doesn't open")
        let message = conversation.staticTexts.firstMatch
        XCTAssertFalse(until(within: 1) { message.exists }, "The server answers")
        try recover()
        expect(message, "The thread stays empty", within: 15)
        expect(messageBox, "Nothing can be written")
    }
}
