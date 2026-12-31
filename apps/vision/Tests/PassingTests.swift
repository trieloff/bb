import Foundation
import Testing

@testable import BBVision

/// What leaves the app when something that waits is passed on.
@MainActor
struct PassingTests {
    private static let address = URL(string: "https://bb.example.com/projects/proj_a/threads/thr_a")

    private func entry(_ kind: Attention.Entry.Kind, _ text: String, detail: String? = nil) -> Attention.Entry {
        var entry = Attention.Entry(
            id: "e", kind: kind, threadID: "thr_a", projectID: "proj_a", projectName: "Harbor",
            title: "Harbor lamps", since: .now, text: text)
        entry.detail = detail
        return entry
    }

    private func parcel(_ entry: Attention.Entry) -> Parcel {
        Parcel(entry, on: ThreadBoard())
    }

    private func words(_ entry: Attention.Entry) -> String? {
        guard case .words(let words) = parcel(entry).shared(from: Self.address) else { return nil }
        return words
    }

    private static let place = "\n\nHarbor\nhttps://bb.example.com/projects/proj_a/threads/thr_a"

    @Test func sharesATaskAndAStepWithoutTheRestOfTheirCard() {
        for kind in [Attention.Entry.Kind.loose, .ready] {
            var task = entry(kind, "Try the lamps on a phone", detail: "Three things are left.")
            task.source = .card(itemID: "l0")
            #expect(words(task) == "Try the lamps on a phone" + Self.place)
        }
    }

    @Test func sharesAQuestionWithItsAnswers() {
        var question = entry(.question, "Which colour?")
        question.options = [
            .init(value: "teal", label: "Teal (Recommended)", description: "As now"), .init(value: "red", label: "Red"),
        ]
        #expect(words(question) == "Which colour?\n\n- Teal (recommended): As now\n- Red" + Self.place)
        question.options = []
        #expect(words(question) == "Which colour?" + Self.place)
    }

    @Test func sharesEachOfSeveralQuestions() {
        var several = entry(.question, "2 questions")
        several.questions = ["Which colour?", "Which size?"].map {
            .init(
                id: $0, prompt: $0, multiSelect: false, allowFreeText: true, options: [.init(value: "a", label: "Any")])
        }
        #expect(words(several) == "Which colour?\n\n- Any\n\nWhich size?\n\n- Any" + Self.place)
        // Its own words aren't among them, so their address isn't either.
        several.links = linked(several.text, ("questions", "https://example.com/a"))
        #expect(words(several) == "Which colour?\n\n- Any\n\nWhich size?\n\n- Any" + Self.place)
    }

    @Test func sharesPlansApprovalsAndWhatStopped() {
        var plan = entry(.plan, "New lamps", detail: "1. Measure\n2. Order")
        plan.options = [.init(value: "allow", label: "Allow")]
        #expect(words(plan) == "New lamps\n\n1. Measure\n2. Order" + Self.place, "Its buttons are no answers")
        #expect(words(entry(.approval, "Run a command", detail: "make lamps")) == "Run a command\n\nmake lamps" + Self.place)
        #expect(words(entry(.stuck, "Stopped halfway")) == "Harbor lamps: Stopped halfway" + Self.place)
    }

    private func linked(_ text: String, _ links: (String, String)...) -> CardLinks {
        CardLinks(
            links: links.map { words, url in
                let range = NSRange(text.range(of: words)!, in: text)
                return .init(at: range.location, length: range.length, url: url)
            })
    }

    @Test func keepsTheLinksInAMessage() {
        let text = #"👩‍👩‍👧 Compare lamps [a\b] with the list"#
        var task = entry(.loose, text)
        task.links = linked(text, (#"lamps [a\b]"#, "https://example.com/a"), ("list", "https://example.com/b_(c)"))
        let message = #"👩‍👩‍👧 Compare [lamps \[a\\b\]](https://example.com/a) with the [list](<https://example.com/b_(c)>)"#
        #expect(parcel(task).quote == message)
        #expect(parcel(task).matter.text == message)
        // As the app itself reads it.
        guard case .paragraph(let read)? = MessageText(message).blocks.first else { return #expect(Bool(false)) }
        #expect(String(read.characters) == text)
        #expect(read.runs.compactMap { $0.link?.absoluteString } == ["https://example.com/a", "https://example.com/b_(c)"])
    }

    @Test func sharesTheAddressesOfLinks() {
        var question = entry(.question, "Is the lamp list right?")
        question.links = linked(question.text, ("lamp list", "https://example.com/a"))
        question.options = [.init(value: "yes", label: "Yes")]
        #expect(words(question) == "Is the lamp list right?\n\n- Yes\nhttps://example.com/a" + Self.place)
        #expect(parcel(question).quote == "Is the [lamp list](https://example.com/a) right?\n\n- Yes")

        var stuck = entry(.stuck, "Main fails", detail: "\nSee #8")
        stuck.links = linked(stuck.text, ("Main", "https://example.com/a"))
        stuck.detailLinks = linked("\nSee #8", ("#8", "https://example.com/8"))
        #expect(
            words(stuck) == "Harbor lamps: Main (https://example.com/a) fails\n\nSee #8 (https://example.com/8)" + Self.place)
        #expect(parcel(stuck).quote == "Harbor lamps: [Main](https://example.com/a) fails\n\nSee [#8](https://example.com/8)")
    }

    @Test func leavesAnAddressAloneAndAKeyOut() {
        var task = entry(.loose, "Try https://example.com/a")
        task.links = linked(task.text, ("https://example.com/a", "https://example.com/a"))
        #expect(words(task) == task.text + Self.place && parcel(task).quote == task.text)
        task = entry(.loose, "Try the lamp")
        task.links = linked(task.text, ("lamp", "https://example.com/?token=abc123"))
        #expect(words(task) == task.text + Self.place && parcel(task).quote == task.text)
    }

    @Test func sharesNothingOfARequestForASecret() {
        let secret = parcel(entry(.secret, "The key for the lamps"))
        #expect(secret.shared(from: Self.address) == nil)
        #expect(secret.matter.words(under: "") == "From @thread:thr_a:\n\n> The key for the lamps")
    }

    @Test func takesATokenOutOfACommandHoweverItsPassedOn() {
        let asked = entry(.approval, "Run a command", detail: "LAMP_TOKEN=abc123 make lamps")
        #expect(words(asked) == "Run a command\n\nLAMP_TOKEN=••• make lamps" + Self.place)
        #expect(!parcel(asked).quote.contains("abc123"))
        #expect(!parcel(asked).matter.words(under: "").contains("abc123"))
    }

    @Test func takesPicturesOfTheQuestionBeforeThoseOfItsAnswers() async throws {
        var question = entry(.question, "Which lamp?")
        question.source = .card(itemID: "q0")
        question.contextImages = [.init(image: "/lamps/all.png")]
        question.options = [
            .init(value: "a", label: "A", image: "/lamps/a.png"), .init(value: "b", label: "B"),
        ]
        #expect(parcel(question).pictures.count == 2)

        let (first, last) = (URL(filePath: "/first.png"), URL(filePath: "/last.png"))
        var some = parcel(entry(.question, "Which lamp?"))
        some.pictures = [
            {
                try? await Task.sleep(for: .milliseconds(50))
                return first
            }, { nil }, { last },
        ]
        #expect(await some.files(within: .seconds(60)) == [first, last])
        some.pictures[0] = {
            try? await Task.sleep(for: .seconds(60))
            return first
        }
        // A busy Mac needs a moment for the others, too.
        #expect(await some.files(within: .seconds(5)) == [last], "One that doesn't come holds it up")
    }

    @Test func givesOnlyTheAddressOfWhatIsOnTheWeb() throws {
        let page = try #require(URL(string: "https://github.com/harbor/lamps/pull/12"))
        let pull = Parcel("#12 New lamps", page: page, threadID: "thr_a", projectID: "proj_a")
        #expect(pull.shared(from: Self.address) == .link(page))
        #expect(pull.quote == "#12 New lamps\n\(page)")
        #expect(pull.matter.words(under: "") == "From @thread:thr_a:\n\n> #12 New lamps\n\n\(page)")
    }

    @Test(arguments: [
        ("curl -H 'Authorization: Bearer abc.def' https://a.example", "curl -H 'Authorization: Bearer •••' https://a.example"),
        ("git clone https://me:hunter2@a.example/b.git", "git clone https://me:•••@a.example/b.git"),
        ("tool --password \"two words\" --fast", "tool --password ••• --fast"),
        ("tool --api-key=abc x", "tool --api-key=••• x"),
        (#"{"password": "abc", "name": "b"}"#, #"{"password": •••, "name": "b"}"#),
        ("curl -u me:hunter2 https://a.example", "curl -u me:••• https://a.example"),
        ("echo ghp_0123456789abcdefABCD", "echo •••"),
        ("open https://a.example/?token=abc&page=2", "open https://a.example/?token=•••&page=2"),
        ("x -----BEGIN PRIVATE KEY-----\nabc\n-----END PRIVATE KEY----- y", "x ••• y"),
        ("echo aB3dE5gH7jK9mN1pQ3sT5vW7yZ9bC1dE", "echo •••"),
    ])
    func takesOutWhatLooksSecret(_ text: String, _ rest: String) {
        #expect(Veil.over(text) == rest)
    }

    @Test(arguments: [
        "curl -H \"Authorization: Bearer $TOKEN\" https://a.example", "git push origin feat/task-lamps",
        "git show 0123456789abcdef0123456789abcdef01234567", "ssh git@a.example", "Is the password field too small?",
        "npm_config_registry is set", "https://docs.example.com/d/aB3dE5gH7jK9mN1pQ3sT5vW7yZ9bC1dE/edit",
    ])
    func leavesEverythingElse(_ text: String) {
        #expect(Veil.over(text) == text)
    }
}
