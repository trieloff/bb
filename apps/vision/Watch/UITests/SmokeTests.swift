import XCTest

/// Goes through the watch app against stand-in-server.mjs, which the environment
/// names: TEST_RUNNER_BB_SERVER, and TEST_RUNNER_BB_CONNECT where it's a bb connect.
/// All tests share a launch; see `Rehearsal`.
@MainActor
final class SmokeTests: XCTestCase {
    private let app = XCUIApplication()
    private static var isLaunched = false

    /// What a test begins with; see stand-in-rehearsal.mjs.
    private struct Beginning: Encodable {
        var server: String?
        var credential: String?
        var isHandedOver = false
        var undoTime = 5.0
        var waiting = "queue"
        var pending: [String: [String]] = [:]
        var leftOut: [String] = []
    }

    override func setUp() async throws { continueAfterFailure = false }

    override func tearDown() async throws {
        guard testRun?.totalFailureCount != 0 else { return }
        picture("failed")
        app.terminate()
        Self.isLaunched = false
    }

    private func address(_ name: String) throws -> String {
        guard let value = ProcessInfo.processInfo.environment[name], !value.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_\(name) to run this.")
        }
        return value
    }

    private func ask(_ path: String, _ body: Data? = nil) throws -> Data {
        var request = URLRequest(
            url: try XCTUnwrap(URL(string: "\(try address("BB_SERVER"))/stand-in/\(path)")))
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        request.timeoutInterval = 30
        let done = expectation(description: path)
        nonisolated(unsafe) var answer: Data?
        URLSession.shared.dataTask(with: request) { data, _, _ in
            answer = data
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 30)
        return try XCTUnwrap(answer)
    }

    /// What the server heard, as text.
    private func heard() throws -> String { String(decoding: try ask("heard"), as: UTF8.self) }

    private func begin(
        having waiting: String = "queue", isConnected: Bool = true, undoTime: Double = 5
    ) throws {
        let server = try address("BB_SERVER")
        if !Self.isLaunched {
            app.launchArguments = ["-rehearse", server]
            app.launch()
            Self.isLaunched = true
        }
        try begin(
            Beginning(server: isConnected ? server : nil, undoTime: undoTime, waiting: waiting))
    }

    private func begin(_ beginning: Beginning) throws {
        struct Answer: Decodable { let hasBegun: Bool }
        let answer = try JSONDecoder().decode(
            Answer.self, from: try ask("start-over", JSONEncoder().encode(beginning)))
        XCTAssertTrue(answer.hasBegun, "The app doesn't begin anew")
    }

    private func until(within seconds: Double = 8, _ isSo: () throws -> Bool) rethrows -> Bool {
        let end = Date.now.addingTimeInterval(seconds)
        while Date.now < end {
            if try isSo() { return true }
            RunLoop.current.run(until: .now.addingTimeInterval(0.05))
        }
        return try isSo()
    }

    private func expect(_ element: XCUIElement, _ message: String, within seconds: Double = 8) {
        guard !until(within: seconds, { element.exists }) else { return }
        XCTFail("\(message)\n\(app.debugDescription)")
    }

    private func picture(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    private func card(_ words: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'card' AND label CONTAINS %@", words))
            .firstMatch
    }

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons.matching(identifier: identifier).firstMatch
    }

    private func isInView(_ element: XCUIElement) -> Bool { element.exists && element.isHittable }

    /// Down to what's below the edge. It goes by more than half the screen, which is
    /// what the next card takes, and stops where the finger does.
    private func reach(_ element: XCUIElement, _ message: String) {
        for _ in 0..<40 where !isInView(element) {
            let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92))
            let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            bottom.press(
                forDuration: 0.02, thenDragTo: top, withVelocity: 400, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(isInView(element), "\(message)\n\(app.debugDescription)")
    }

    // MARK: - Tests

    func testGoesThroughTheCards() throws {
        try begin()
        expect(card("Main fails"), "What's stuck comes first")
        XCTAssertTrue(card("Main fails").label.contains("1 of 9"))
        // Past the answers below it, and on.
        XCUIDevice.shared.rotateDigitalCrown(delta: 2)
        XCTAssertTrue(until { !isInView(card("Main fails")) }, "The Crown leads nowhere")
        reach(card("When does release"), "The third card doesn't come")
        XCTAssertTrue(card("When does release").label.contains("3 of 9"))
    }

    func testAnswersAndGoesOn() throws {
        try begin(undoTime: 1)
        expect(button("answer-ask"), "Nothing is suggested")
        button("answer-ask").tap()
        expect(app.staticTexts["Undo"].firstMatch, "It can't be taken back")
        expect(card("Which teal"), "The next card doesn't come")
        XCTAssertTrue(try heard().contains("\"action\":\"ask\""))
    }

    func testTakesAnAnswerBack() throws {
        try begin()
        expect(button("answer-ask"), "Nothing is suggested")
        button("answer-ask").tap()
        expect(button("undo-answer"), "It can't be taken back")
        picture("sent")
        button("undo-answer").tap()
        expect(card("Main fails"), "The card isn't back")
        XCTAssertTrue(try until { try heard().contains("undone") })
    }

    func testIsCalmAndLeadsToTheCoordinators() throws {
        try begin(having: "calm")
        expect(app.descendants(matching: .any)["nothing-waits"], "Something waits")
        picture("calm")
        reach(button("coordinators"), "There's no way to the coordinators")
        button("coordinators").tap()
        let mate = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Harbor'")).firstMatch
        reach(mate, "Harbor isn't in the list")
        picture("coordinators")
        mate.tap()
        expect(button("say"), "Nothing can be said to one")
        picture("coordinator")
    }

    func testSaysItInOnesOwnWords() throws {
        try begin(having: "calm", undoTime: 1)
        reach(button("coordinators"), "There's no way to the coordinators")
        button("coordinators").tap()
        let mate = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Harbor'")).firstMatch
        reach(mate, "Harbor isn't in the list")
        mate.tap()
        expect(button("write"), "Nothing can be written to one")
        button("write").tap()
        let field = app.textViews.matching(NSPredicate(format: "placeholderValue == 'To Harbor'"))
            .firstMatch
        expect(field, "The system doesn't ask for words")
        picture("writing")
        field.typeText("Good night")
        app.buttons["Done"].firstMatch.tap()
        expect(app.staticTexts["Undo"].firstMatch, "It can't be taken back")
        XCTAssertTrue(try until { try heard().contains("Good night") })
    }

    func testAnswersByVoice() throws {
        try begin(having: "long", undoTime: 2)
        reach(button("say"), "Nothing can be said")
        button("say").tap()
        expect(app.staticTexts["To Willow"], "It doesn't say whom it's for")
        // The bars fill the screen after a while.
        RunLoop.current.run(until: .now.addingTimeInterval(2))
        picture("listening")
        button("send-voice").tap()
        expect(app.staticTexts["Rather the darker one."], "It doesn't show what was understood")
        picture("understood")
        button("undo-answer").tap()
        expect(card("The export"), "The card isn't back")
        XCTAssertTrue(try until { try heard().contains("undone") })
        // It's done as soon as the finger is up.
        reach(button("say"), "Nothing can be said")
        button("say").press(forDuration: 1.5)
        expect(app.staticTexts["Rather the darker one."], "Holding it down says nothing")
        XCTAssertTrue(try until { try heard().contains("\"text\":\"Rather the darker one.\"") })
    }

    func testSaysWhyNothingWasWrittenDown() throws {
        try begin(having: "calm")
        reach(button("coordinators"), "There's no way to the coordinators")
        button("coordinators").tap()
        let mate = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Harbor'")).firstMatch
        reach(mate, "Harbor isn't in the list")
        mate.tap()
        expect(button("say"), "Nothing can be said to one")
        button("say").tap()
        expect(button("send-voice"), "It doesn't listen")
        RunLoop.current.run(until: .now.addingTimeInterval(0.6))
        button("send-voice").tap()
        expect(app.staticTexts["bb isn’t set up for voice."], "It doesn't say why")
        picture("no-voice")
    }

    func testHoldsALineAndSaysHowItHeld() throws {
        try begin(having: "calm")
        reach(button("open-line"), "The trial isn't offered")
        button("open-line").tap()
        reach(button("line-Sound"), "It can't be begun")
        button("line-Sound").tap()
        expect(app.staticTexts["Harbor asks which teal."], "Nothing is heard")
        picture("line")
        expect(app.staticTexts["Broke once"], "It doesn't notice that it broke")
        expect(app.staticTexts["Open"], "It doesn't come back")
        reach(button("hang-up"), "It can't be hung up")
        button("hang-up").tap()
        expect(
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS 'Wrist never down'")).firstMatch,
            "It doesn't say how it held")
        picture("line-result")
        let log = try heard()
        XCTAssertTrue(log.contains("\"line\":\"stop\",\"sound\":true"), log)
    }

    func testLeavesUnsaidWhatIsCancelled() throws {
        try begin(having: "long")
        reach(button("say"), "Nothing can be said")
        button("say").tap()
        expect(button("send-voice"), "It doesn't listen")
        button("cancel-voice").tap()
        expect(button("say"), "The card isn't back")
        XCTAssertFalse(try heard().contains("voice"))
    }

    func testNeedsTheIPhoneAndTakesWhatItHandsOver() throws {
        try begin(isConnected: false)
        expect(app.staticTexts["Open bb on your iPhone"], "It doesn't say what to do")
        picture("no-server")
        let connect = try XCTUnwrap(URLComponents(string: try address("BB_CONNECT")))
        let port = try XCTUnwrap(connect.port)
        try begin(
            Beginning(
                server: "http://bee.localhost:\(port)", credential: "device-secret",
                isHandedOver: true))
        expect(card("Main fails"), "It doesn't take what the iPhone hands over")
        // One the server doesn't take any more.
        try begin(
            Beginning(
                server: "http://bee.localhost:\(port)", credential: "revoked", isHandedOver: true))
        expect(app.staticTexts["Open bb on your iPhone"], "It keeps a way in that's gone")
    }

    func testShowsEachKindOfCard() throws {
        try begin(having: "long")
        expect(card("The export"), "The long question isn't there")
        picture("long-1")
        reach(button("answer-One file for all, with the months as chapters"), "No suggestion")
        picture("long-2")
        try begin()
        expect(card("Main fails"), "Nothing is stuck")
        picture("stuck")
        for (number, words) in [
            "Which teal", "When does release", "Lets the shop", "Run this command",
            "Split the editor", "Should the cart", "Publish the new guide", "3 things",
        ].enumerated() {
            reach(card(words), "\(words) isn't there")
            RunLoop.current.run(until: .now.addingTimeInterval(0.6))
            picture("card-\(number + 2)")
        }
    }
}
