#if os(iOS)
    import Foundation
    import Testing

    @testable import BBVision

    private func entry(_ id: String, _ kind: Attention.Entry.Kind) -> Attention.Entry {
        Attention.Entry(
            id: id, kind: kind, threadID: "thread-\(id)", projectID: "p", title: "Harbor Coordinator",
            since: Date(timeIntervalSince1970: 0), text: "Text of \(id)")
    }

    /// A server that takes a request and never answers it.
    private final class SilentStub: URLProtocol, @unchecked Sendable {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {}
        override func stopLoading() {}
    }

    @MainActor
    struct CarTests {
        /// After a talk there was only a spinner, also when nothing waited.
        @Test func neverLeavesTheListWithoutWords() {
            let empty = CarPlan.Blank(isRead: true, problem: nil, isTalkOver: true)
            #expect(empty.title == "Talk ended" && empty.detail == "Nothing to decide" && !empty.isBusy)
            let reading = CarPlan.Blank(isRead: false, problem: nil, isTalkOver: true)
            #expect(reading.title == "Talk ended" && reading.detail == "Getting what’s for you" && reading.isBusy)
            let away = CarPlan.Blank(isRead: false, problem: .unreachable, isTalkOver: true)
            #expect(away.title == "Can’t reach bb" && away.canTryAgain && !away.isBusy)
        }

        @Test func saysSoWhenTheServerKeepsSilent() async throws {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [SilentStub.self]
            let server = ServerProfile(
                id: "silent", label: "Silent", serverURL: URL(string: "http://silent.example.test")!, mode: .direct)
            let client = ConnectClient(session: URLSession(configuration: configuration))
            let link = ServerLink(profile: server, credential: nil, client: client)
            let desk = CarDesk(link: link, patience: .milliseconds(20))
            desk.follow(true)
            for await problem in Observations({ desk.problem }) where problem != nil { break }
            #expect(desk.problem == .unreachable && desk.stops == nil)
            desk.tryAgain()
            #expect(desk.problem == nil)
            desk.close()
        }

        @Test func listsWhatCanBeDecidedThere() {
            var question = entry("a", .question)
            question.short = "Which teal?"
            let stops: [Attention.Stop] = [
                .one(question), .one(entry("b", .secret)), .loose([entry("c", .loose)]), .one(entry("d", .plan)),
            ]
            let rows = CarPlan.rows(stops, most: 12)
            #expect(rows.map(\.id) == ["a", "d"])
            #expect(rows[0].title == "Which teal?" && rows[0].detail == "Harbor")
            #expect(rows[1].title == "Text of d")
            #expect(CarPlan.rows(stops, most: 1).count == 1)
        }

        @Test func showsAColourInsteadOfItsCode() {
            var question = entry("a", .question)
            question.options = ["Teal #14B8A6", "#5AD8B4", "Neither"].map { .init(value: $0, label: $0) }
            #expect(CarPlan.answers(to: question, most: 3).map(CarPlan.title) == ["Teal", "#5AD8B4", "Neither"])
        }

        @Test func showsDesignsAndColoursLarge() {
            var question = entry("a", .question)
            question.options = ["Yes", "No"].map { .init(value: $0, label: $0) }
            #expect(!CarPlan.isVisual(question))
            question.options.append(.init(value: "Teal", label: "Teal #14B8A6"))
            #expect(CarPlan.isVisual(question))
            question.options = [.init(value: "Round", label: "Round", image: "round.png")]
            #expect(CarPlan.isVisual(question))
        }

        @Test func looksForThePicturesOfAQuestionAndItsAnswers() {
            var question = entry("a", .question)
            question.source = .card(itemID: "q1")
            question.contextImages = ["1", "2", "3", "4"].map { .init(image: $0) }
            question.options = [
                .init(value: "Plain", label: "Plain"), .init(value: "Round", label: "Round", image: "round.png"),
            ]
            let pictures = CarPlan.pictures(of: question)
            #expect(pictures.map(\.address) == ["1", "2", "3", "round.png"])
            #expect(pictures.map(\.place) == [.context(0), .context(1), .context(2), .option(1)])
        }

        @Test func neverLeavesOutTheSuggestedAnswer() {
            var question = entry("a", .question)
            question.options = ["1", "2", "3", "4"].map { .init(value: $0, label: $0) }
            question.recommended = "4"
            #expect(CarPlan.answers(to: question, most: 3).map(\.id) == ["1", "2", "4"])
            #expect(CarPlan.answers(to: question, most: 4).count == 4)
        }

        @Test func showsWhoIsToBeHeard() async {
            let line = OpenLine(
                request: {
                    try await Task.sleep(for: .seconds(60))
                    throw CancellationError()
                }, sound: { _ in PretendSound() })
            #expect(CarPlan.Voice(line) == nil)
            await line.start()
            #expect(CarPlan.Voice(line) == .connecting)
            line.receive(#"{"type":"ready"}"#)
            #expect(CarPlan.Voice(line) == .listening)
            line.receive(#"{"type":"working","isWorking":true}"#)
            #expect(CarPlan.Voice(line) == .working)
            line.receive(#"{"type":"working","isWorking":false}"#)
            #expect(CarPlan.Voice(line) == .listening)
            line.setMuted(true)
            #expect(CarPlan.Voice(line) == .muted)
            line.hangUp()
            #expect(CarPlan.Voice(line) == nil)
        }

        /// CarPlay shows nothing for a picture that's missing, and takes no more than five states.
        @Test func hasTheOrbForEveryState() {
            #expect(CarPlan.Voice.allCases.map { CarSign.files(of: $0).count } == [30, 24, 30, 36, 1])
            #expect(CarSign.voice(.muted).size == CGSize(width: 150, height: 150))
        }

        @Test func saysWhatKeepsItFromTheServer() async {
            #expect(CarPlan.Problem(ServerLink.Failure.status(401)) == .needsPhone)
            #expect(CarPlan.Problem(ServerLink.Failure.status(404)) == .noQueue)
            #expect(CarPlan.Problem(URLError(.timedOut)) == .unreachable)
            let desk = CarDesk(link: nil)
            #expect(desk.problem == .needsPhone)
            await desk.talk()
            #expect(!desk.line.isLive)
        }
    }
#endif
