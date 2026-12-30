import XCTest

/// Goes through the watch app against stand-in-server.mjs, which the environment
/// names: TEST_RUNNER_BB_SERVER, and TEST_RUNNER_BB_CONNECT where it's a bb connect.
/// All tests share a launch; see `Rehearsal`.
@MainActor
final class SmokeTests: XCTestCase {
    private let app = XCUIApplication()
    private static var isLaunched = false
    /// How many times longer all waits are: more than once on a slow Mac.
    private let patience = ProcessInfo.processInfo.environment["BB_PATIENCE"].flatMap(Double.init) ?? 1

    /// What a test begins with; see stand-in-rehearsal.mjs.
    private struct Beginning: Encodable {
        var server: String?
        var credential: String?
        var isHandedOver = false
        /// Only for a test of what comes once an answer can't be taken back any more.
        var undoTime: Double?
        var waiting = "queue"
        var pending: [String: [String]] = [:]
        var leftOut: [String] = []
        var talks: String?
        var isLowered = false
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
        having waiting: String = "queue", isConnected: Bool = true, undoTime: Double? = nil
    ) throws {
        let server = try address("BB_SERVER")
        try begin(
            Beginning(server: isConnected ? server : nil, undoTime: undoTime.map { $0 * patience }, waiting: waiting))
    }

    private func begin(_ beginning: Beginning) throws {
        struct Answer: Decodable { let hasBegun: Bool }
        if !Self.isLaunched {
            app.launchArguments = ["-rehearse", try address("BB_SERVER")]
            if ProcessInfo.processInfo.environment["BB_LINGERS"] == "1" {
                app.launchArguments += ["-lingers", "YES"]
            }
            app.launch()
            Self.isLaunched = true
        }
        let answer = try JSONDecoder().decode(
            Answer.self, from: try ask("start-over", JSONEncoder().encode(beginning)))
        XCTAssertTrue(answer.hasBegun, "The app doesn't begin anew")
    }

    private func until(within seconds: Double = 8, _ isSo: () throws -> Bool) rethrows -> Bool {
        let end = Date.now.addingTimeInterval(seconds * patience)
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

    /// What's in the corner for the card in front.
    private func sign(_ place: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'sign' AND label CONTAINS %@", place))
            .firstMatch
    }

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons.matching(identifier: identifier).firstMatch
    }

    private func isInView(_ element: XCUIElement) -> Bool { element.exists && element.isHittable }

    /// Down to what's below the edge, from above the buttons at the bottom. It goes by
    /// more than half the screen, which is what the next card takes, and stops where the
    /// finger does.
    private func reach(_ element: XCUIElement, _ message: String) {
        // It may be on its way by itself.
        _ = until(within: 1) { isInView(element) }
        for _ in 0..<40 where !isInView(element) { pull(from: 0.72, to: 0.1) }
        XCTAssertTrue(isInView(element), "\(message)\n\(app.debugDescription)")
    }

    private func pull(from bottom: Double, to top: Double, isSlow: Bool = false) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: bottom)).press(
            forDuration: 0.02,
            thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: top)),
            withVelocity: isSlow ? 80 : 400, thenHoldForDuration: isSlow ? 0.4 : 0.1)
    }

    /// From the talk, which the app opens with, to the first card.
    private func openCards() {
        expect(button("what-waits"), "It doesn't say that something waits")
        button("what-waits").tap()
    }

    // MARK: - Tests

    func testGoesThroughTheCards() throws {
        try begin()
        openCards()
        expect(card("Main fails"), "What's stuck comes first")
        XCTAssertTrue(sign("1 of 9").exists, "The sign doesn't say which it is")
        XCUIDevice.shared.rotateDigitalCrown(delta: 2)
        XCTAssertTrue(until { !isInView(card("Main fails")) }, "The Crown leads nowhere")
        // It goes past several.
        try begin()
        openCards()
        reach(card("When does release"), "The third card doesn't come")
        XCTAssertTrue(until { sign("3 of 9").exists }, "The sign doesn't say which it is")
    }

    func testAnswersAndGoesOn() throws {
        try begin(undoTime: 1)
        openCards()
        expect(button("answer-ask"), "Nothing is suggested")
        button("answer-ask").tap()
        expect(button("undo-answer"), "It can't be taken back")
        expect(card("Which teal"), "The next card doesn't come")
        XCTAssertTrue(try heard().contains("\"action\":\"ask\""))
    }

    /// What isn't suggested is a page further.
    func testGivesAnotherAnswer() throws {
        try begin()
        openCards()
        reach(card("Which teal"), "The question isn't there")
        expect(button("more-answers"), "The other answers have gone")
        button("more-answers").tap()
        reach(button("answer-Mint #5AD8B4"), "There's only the suggestion")
        picture("more-answers")
        button("answer-Mint #5AD8B4").tap()
        expect(button("undo-answer"), "It can't be taken back")
        XCTAssertTrue(try until { try heard().contains("Mint #5AD8B4") }, "It isn't sent")
    }

    func testTakesAnAnswerBack() throws {
        try begin()
        openCards()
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
        expect(button("talk-start"), "It doesn't offer to talk")
        XCTAssertFalse(button("what-waits").exists, "Something waits")
        picture("calm-talk")
        XCTAssertTrue(isInView(button("all-coordinators")), "The coordinators are far")
        reach(app.descendants(matching: .any)["nothing-waits"], "Something waits")
        picture("calm")
        reach(button("coordinators"), "There's no way to the coordinators")
        button("coordinators").tap()
        let mate = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Harbor'")).firstMatch
        reach(mate, "Harbor isn't in the list")
        picture("coordinators")
        mate.tap()
        expect(button("talk-about"), "Nothing can be said to one")
        picture("coordinator")
    }

    func testSaysItInOnesOwnWords() throws {
        try begin(having: "calm")
        reach(button("coordinators"), "There's no way to the coordinators")
        button("coordinators").tap()
        let mate = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Harbor'")).firstMatch
        reach(mate, "Harbor isn't in the list")
        mate.tap()
        expect(button("write"), "Nothing can be written to one")
        // The page may still be coming in.
        RunLoop.current.run(until: .now.addingTimeInterval(0.6))
        button("write").tap()
        let field = app.textViews.matching(NSPredicate(format: "placeholderValue == 'To Harbor'"))
            .firstMatch
        expect(field, "The system doesn't ask for words")
        picture("writing")
        field.typeText("Good night")
        app.buttons["Done"].firstMatch.tap()
        expect(button("undo-answer"), "It can't be taken back")
        XCTAssertTrue(try until { try heard().contains("Good night") })
    }

    func testSendsAgainWhatDidNotGoOut() throws {
        try begin(having: "calm")
        reach(button("coordinators"), "There's no way to the coordinators")
        button("coordinators").tap()
        let mate = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Harbor'")).firstMatch
        reach(mate, "Harbor isn't in the list")
        mate.tap()
        expect(button("write"), "Nothing can be written to one")
        // The page may still be coming in.
        RunLoop.current.run(until: .now.addingTimeInterval(0.6))
        _ = try ask("fail", Data(#"{"path":"/send$","status":500}"#.utf8))
        button("write").tap()
        let field = app.textViews.matching(NSPredicate(format: "placeholderValue == 'To Harbor'"))
            .firstMatch
        expect(field, "The system doesn't ask for words")
        field.typeText("Good night")
        app.buttons["Done"].firstMatch.tap()
        let again = app.buttons["Try again"].firstMatch
        expect(again, "It can't be sent again")
        picture("not-sent")
        XCTAssertFalse(try heard().contains("Good night"))
        _ = try ask("recover", Data())
        again.tap()
        expect(button("undo-answer"), "It doesn't go out")
        XCTAssertTrue(try until { try heard().contains("Good night") })
    }

    /// Several questions take words of one's own, which the server writes down.
    private func openQuestions() {
        reach(card("When does release"), "The questions aren't there")
        reach(button("answer-questions"), "They can't be answered")
        button("answer-questions").tap()
    }

    func testSaysAnAnswerInAForm() throws {
        try begin()
        openQuestions()
        reach(button("say"), "Nothing can be said")
        button("say").tap()
        expect(app.staticTexts["To Falcon"], "It doesn't say whom it's for")
        // The bars fill the screen after a while.
        RunLoop.current.run(until: .now.addingTimeInterval(2))
        picture("listening")
        button("send-voice").tap()
        expect(button("say"), "The form isn't back")
        XCTAssertTrue(
            until { button("say").label.contains("Rather the darker one.") },
            "It doesn't show what was understood")
        picture("understood")
        // A finger is held on the middle of it, which on a large watch is still below the edge.
        let free = app.frame.maxY * 0.35...app.frame.maxY * 0.85
        for _ in 0..<8 where !free.contains(button("say").frame.midY) {
            let isBelow = button("say").frame.midY > free.upperBound
            pull(from: isBelow ? 0.7 : 0.5, to: isBelow ? 0.5 : 0.7, isSlow: true)
        }
        XCTAssertTrue(free.contains(button("say").frame.midY), "\(button("say").frame)")
        picture("before-holding")
        // It's done as soon as the finger is up.
        button("say").press(forDuration: 1.5)
        XCTAssertTrue(try until { try heard().components(separatedBy: "\"voice\"").count > 2 })
    }

    func testTalksWithDoubbleV() throws {
        try begin()
        expect(button("talk-start"), "The app doesn't open with the talk")
        picture("talk-start")
        button("talk-start").tap()
        let words = app.descendants(matching: .any)["talk-words"].firstMatch
        XCTAssertTrue(until { words.label.contains("Harbor asks which teal.") }, "Nothing is heard")
        picture("talk")
        XCTAssertTrue(until { words.label.contains("Reconnecting") }, "It doesn't notice that it broke")
        expect(button("talk-undo"), "It doesn't come back with what was answered")
        XCTAssertTrue(button("talk-undo").label.contains("Teal, to Harbor"))
        picture("talk-answer")
        button("talk-undo").tap()
        XCTAssertTrue(until { !button("talk-undo").exists }, "It can't be taken back: \((try? heard()) ?? "")")
        XCTAssertTrue(try heard().contains("\"line\":\"undo\",\"answerId\":\"answer_1\""))
        button("talk-mute").tap()
        XCTAssertTrue(until { words.label.contains("Muted") })
        picture("talk-muted")
        // It goes on beside the card, and hears what's answered there by hand.
        words.tap()
        expect(card("Which teal"), "What it's about doesn't lead to its card")
        reach(button("answer-Teal #14B8A6"), "It can't be answered by hand")
        button("answer-Teal #14B8A6").tap()
        XCTAssertTrue(try until { try heard().contains("\"line\":\"answered\"") }, "The voice isn't told")
        button("undo-answer").tap()
        XCTAssertTrue(try until { try heard().contains("\"isUndone\":true") })
        reach(button("talk-about"), "The card doesn't lead back")
        button("talk-about").tap()
        expect(button("hang-up"), "The talk is over")
        button("hang-up").tap()
        expect(button("talk-start"), "It can't be hung up")
        let log = try heard()
        XCTAssertTrue(log.contains("\"line\":\"stop\",\"sound\":true"), log)
    }

    /// The buttons stay where they are, and nobody else reads what's said.
    func testTalksWithTheWristDown() throws {
        try begin(Beginning(server: try address("BB_SERVER"), isLowered: true))
        expect(button("talk-start"), "The way to talk has gone")
        picture("dim-start")
        button("talk-start").tap()
        let words = app.descendants(matching: .any)["talk-words"].firstMatch
        XCTAssertTrue(
            until {
                XCTAssertFalse(words.exists && words.label.contains("Harbor"), "It shows what's said")
                return words.exists && words.label.contains("Reconnecting")
            }, "It doesn't say that it broke")
        XCTAssertTrue(until { !words.exists || !words.label.contains("Reconnecting") })
        XCTAssertFalse(words.exists && words.label.contains("Harbor"), "It shows what's said")
        XCTAssertTrue(button("talk-mute").exists && button("hang-up").exists, "The buttons go")
        picture("dim-talk")
        button("hang-up").tap()
        openCards()
        reach(card("Main fails"), "There's no card")
        picture("dim-card")
    }

    func testTalksAboutACard() throws {
        try begin(having: "long")
        openCards()
        reach(button("talk-about"), "Nothing can be said about it")
        picture("talk-about")
        button("talk-about").tap()
        expect(button("hang-up"), "The talk doesn't begin")
        XCTAssertTrue(
            try until { try heard().contains("\"line\":\"start\",\"about\":\"thr_flock_willow\"") },
            (try? heard()) ?? "")
        button("hang-up").tap()
    }

    func testSaysWhyItCannotTalk() throws {
        try begin(Beginning(server: try address("BB_SERVER"), talks: "none"))
        expect(button("talk-start"), "It doesn't offer to talk")
        button("talk-start").tap()
        let reason = app.descendants(matching: .any)["talk-over"].firstMatch
        expect(reason, "It doesn't say why")
        XCTAssertEqual(reason.label, "Needs bb’s Audio plugin.")
        XCTAssertTrue(isInView(button("what-waits")), "What waits has gone")
        picture("no-voice")
    }

    func testLeavesUnsaidWhatIsCancelled() throws {
        try begin()
        openQuestions()
        reach(button("say"), "Nothing can be said")
        button("say").tap()
        expect(button("send-voice"), "It doesn't listen")
        button("cancel-voice").tap()
        expect(button("say"), "The card isn't back")
        XCTAssertFalse(try heard().contains("voice"))
    }

    func testNeedsTheIPhoneAndTakesWhatItHandsOver() throws {
        try begin(isConnected: false)
        expect(app.staticTexts["Open DoubbleV on your iPhone"], "It doesn't say what to do")
        picture("no-server")
        let connect = try XCTUnwrap(URLComponents(string: try address("BB_CONNECT")))
        let port = try XCTUnwrap(connect.port)
        try begin(
            Beginning(
                server: "http://bee.localhost:\(port)", credential: "device-secret",
                isHandedOver: true))
        openCards()
        expect(card("Main fails"), "It doesn't take what the iPhone hands over")
        // One the server doesn't take any more.
        try begin(
            Beginning(
                server: "http://bee.localhost:\(port)", credential: "revoked", isHandedOver: true))
        expect(app.staticTexts["Open DoubbleV on your iPhone"], "It keeps a way in that's gone")
    }

    func testShowsEachKindOfCard() throws {
        try begin(having: "long")
        openCards()
        expect(card("The export"), "The long question isn't there")
        picture("long-1")
        reach(button("answer-One file for all, with the months as chapters"), "No suggestion")
        picture("long-2")
        try begin()
        openCards()
        expect(card("Main fails"), "Nothing is stuck")
        picture("stuck")
        for (number, words) in [
            "Which teal", "When does release", "Lets the shop", "Run this command",
            "Split the editor", "Should the cart", "Publish the new guide",
        ].enumerated() {
            reach(card(words), "\(words) isn't there")
            RunLoop.current.run(until: .now.addingTimeInterval(0.6))
            picture("card-\(number + 2)")
            guard words == "Should the cart" else { continue }
            reach(button("answer-Keep them for a day"), "A long suggestion isn't there")
            picture("card-\(number + 2)-answers")
        }
        let small = app.buttons.matching(NSPredicate(format: "label CONTAINS 'chart labels'")).firstMatch
        reach(small, "The small things aren't there")
        picture("card-9")
    }
}
