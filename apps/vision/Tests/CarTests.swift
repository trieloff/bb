#if os(iOS)
    import Foundation
    import Testing

    @testable import BBVision

    private func entry(_ id: String, _ kind: Attention.Entry.Kind) -> Attention.Entry {
        Attention.Entry(
            id: id, kind: kind, threadID: "thread-\(id)", projectID: "p", title: "Harbor Coordinator",
            since: Date(timeIntervalSince1970: 0), text: "Text of \(id)")
    }

    @MainActor
    struct CarTests {
        @Test func listsEachThingThatWaits() {
            var question = entry("a", .question)
            question.short = "Which teal?"
            let stops: [Attention.Stop] = [.one(question), .loose([entry("b", .loose), entry("c", .loose)])]
            let rows = CarPlan.rows(stops, most: 12, at: Date(timeIntervalSince1970: 31 * 60))
            let half = Date(timeIntervalSince1970: 0).span(until: Date(timeIntervalSince1970: 31 * 60))
            #expect(rows.map(\.id) == ["a", "b", "c"])
            #expect(rows[0].title == "Which teal?" && rows[0].detail == "Harbor · \(half)")
            #expect(rows[1].title == "Text of b" && rows[1].detail == "Harbor · \(half)")
            #expect(CarPlan.rows(stops, most: 2).count == 2)
        }

        @Test func leavesOutKeysWhichNobodyCanTypeThere() {
            let stops: [Attention.Stop] = [.one(entry("a", .secret)), .one(entry("b", .question))]
            #expect(CarPlan.rows(stops, most: 1).map(\.id) == ["b"])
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
            line.setMuted(true)
            #expect(CarPlan.Voice(line) == .muted)
            line.hangUp()
            #expect(CarPlan.Voice(line) == nil)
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
