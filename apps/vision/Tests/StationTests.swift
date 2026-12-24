#if os(visionOS)
    import Foundation
    import RealityKit
    import Testing

    @testable import BBVision

    @MainActor
    struct StationTests {
        private func thread(
            _ id: String, _ state: ThreadSummary.State = .idle, title: String = "T"
        ) -> ThreadSummary {
            ThreadSummary(
                id: id, projectID: "p", projectName: "P", title: title, state: state,
                isUnread: false, isPinned: false, updatedAt: .distantPast)
        }

        @Test func countsWhatACoordinatorReports() {
            let coordinator = Coordinator(
                id: "c", headline: nil, openQuestions: 1, openThreads: 2,
                metrics: .init(open: 2, draft: 3, failing: 3, issues: 63, closedPerDay: 20.6))
            let station = Station(
                thread("c", title: "Webshop Coordinator"), coordinator,
                workers: [thread("a"), thread("b", .running)])
            #expect(station.title == "Webshop")
            #expect(station.workers.map(\.id) == ["b", "a"])
            #expect(station.pulls.map(\.isDraft) == [false, false, true, true, true])
            #expect(station.pulls.map(\.isFailing) == [true, true, true, false, false])
            #expect(
                station.summary
                    == "1 open question, 5 pull requests, 3 failing, 63 open issues, "
                    + "\(20.6.formatted()) done a day, 1 thread running")
        }

        /// The question mark on a tower, in words.
        @Test func namesTheQuestionsItCounts() async throws {
            let subject = { (id: String) in
                DecisionInbox.Subject(
                    id: id, projectID: "p", projectName: nil, title: "T", date: .distantPast)
            }
            let card = DecisionInbox.Card(
                subject: subject("c"), summary: "S",
                items: [
                    .init(id: "q1", kind: .question, text: "Which?", state: .open),
                    .init(id: "q2", kind: .question, text: "When?", state: .answered),
                    .init(id: "n", kind: .next, text: "Go", state: .open),
                ])
            let other = DecisionInbox.Card(subject: subject("a"), summary: "S", items: card.items)
            let inquiry = DecisionInbox.Inquiry(
                subject: subject("c"), id: "i", via: "resolve",
                questions: [
                    .init(id: "x", prompt: "Who?", multiSelect: false, allowFreeText: true, options: [])
                ])
            let inbox = DecisionInbox(inquiries: [inquiry], cards: [other, card])
            let coordinator = Coordinator(id: "c", headline: nil, openQuestions: 2, openThreads: 1)
            let station = Station(thread("c"), coordinator, workers: [thread("a")])

            let asked = station.asked(in: inbox, isPersonal: false, card: inbox.card)
            #expect(asked.map(\.text) == ["Who?", "Which?"])
            #expect(asked.map(\.isOnCard) == [false, true])
            // The personal project's threads count as its coordinator's own.
            let all = station.asked(in: inbox, isPersonal: true, card: inbox.card)
            #expect(all.map(\.threadID) == ["c", "c", "a"] && Set(all.map(\.id)).count == 3)
        }

        /// A project without a repository has its threads to go by.
        @Test func countsThreadsWithoutARepository() {
            let coordinator = Coordinator(
                id: "c", headline: nil, openQuestions: 0, openThreads: 0,
                archivedPulls: .init(open: 2, draft: 1, merged: 31, closed: 2), threadsPerDay: 4.7)
            let station = Station(thread("c"), coordinator, workers: [])
            #expect(station.pulls.count == 3 && station.throughput == 4.7 && station.isActive)
        }

        @Test func namesOnlyWhatIsLeftToName() {
            #expect(Station.title("slicc-agent coordinator") == "slicc-agent")
            #expect(Station.title("Coordinator") == "Coordinator")
            #expect(Station.title("Release Agent") == "Release Agent")
        }

        @Test func fitsEveryTowerInTheVolume() {
            let size = OverviewVolume.size
            for count in 1...OverviewScene.capacity {
                let places = (0..<count).map { OverviewScene.position($0, of: count) }
                #expect(Set(places).count == count)
                for place in places {
                    #expect(abs(place.x) + Tower.width / 2 <= Float(size.width) / 2)
                    #expect(place.y + Tower.stackHeight + 0.07 <= Float(size.height) / 2)
                }
            }
            #expect(Tower.pitch(of: 100) * 100 <= Tower.stackHeight + 0.0001)
            #expect(Tower.beads(0.3) == 0 && Tower.beads(20.6) == 21 && Tower.beads(500) == 36)
        }

        /// The closest any two towers get, so none stands in another.
        @Test func keepsTowersApart() {
            for count in 2...OverviewScene.capacity {
                let places = (0..<count).map { OverviewScene.position($0, of: count) }
                for (index, place) in places.enumerated() {
                    for other in places[(index + 1)...] {
                        #expect(distance(place, other) > 2 * Tower.baseRadius(issues: 1000))
                    }
                }
            }
        }
    }
#endif
