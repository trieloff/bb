import Foundation
import Testing

@testable import BBVision

/// The way back and forward through what a window has shown.
struct JourneyTests {
    private func stop(_ id: String, _ tab: AppTab = .work) -> Journey.Stop {
        .init(thread: ThreadReference(profileID: "s", threadID: id, projectID: "p"), tab: tab)
    }

    private func journey(_ ids: String...) -> Journey {
        var journey = Journey()
        for id in ids { journey.visit(stop(id)) }
        return journey
    }

    private func names(_ ways: [Int], _ journey: Journey) -> [String] {
        ways.map { journey.stops[$0].thread?.threadID ?? "Inbox" }
    }

    @Test func goesBackAndForward() {
        var journey = journey("a", "b", "c")
        #expect(names(journey.behind, journey) == ["b", "a"] && journey.ahead.isEmpty)
        journey.go(to: 1)
        #expect(journey.here == stop("b"))
        // The window says where it is once it's there, which is no step.
        journey.visit(stop("b"))
        #expect(names(journey.behind, journey) == ["a"] && names(journey.ahead, journey) == ["c"])
    }

    @Test func dropsWhatWasAheadOnceSomethingElseOpens() {
        var journey = journey("a", "b", "c")
        journey.go(to: 0)
        journey.visit(stop("d"))
        #expect(names(journey.behind, journey) == ["a"] && journey.ahead.isEmpty)
    }

    @Test func addsAStepForAThreadItWasInBefore() {
        let journey = journey("a", "b", "a")
        #expect(names(journey.behind, journey) == ["b", "a"])
    }

    @Test func passesOverThreadsThatAreGone() {
        var journey = journey("a", "b", "a", "c")
        journey.note(["a", "b", "c"])
        journey.note(["a", "c"])
        // Without the one between them, two steps are the same place.
        #expect(names(journey.behind, journey) == ["a"] && journey.gone == ["b"])
        // Taking it back brings it back.
        journey.note(["a", "b", "c"])
        #expect(names(journey.behind, journey) == ["a", "b", "a"])
    }

    @Test func keepsThreadsThatWereNeverInTheList() {
        var journey = journey("archived", "b")
        journey.note(["b"])
        #expect(names(journey.behind, journey) == ["archived"])
    }

    @Test func leadsBackToTheThreadFromAList() {
        var journey = journey("a", "b")
        journey.visit(nil)
        #expect(names(journey.behind, journey) == ["b", "a"])
        // To the same one is no step.
        journey.visit(stop("b"))
        #expect(names(journey.behind, journey) == ["a"])
    }

    @Test func tellsTheInboxFromTheLists() {
        var journey = Journey()
        journey.visit(stop("a", .work))
        journey.visit(stop("a", .projects))
        #expect(journey.stops == [stop("a", .projects)], "Another list beside it is no step")
        journey.visit(stop("a", .inbox))
        #expect(journey.behind.map { journey.stops[$0] } == [stop("a", .projects)])
    }

    @Test func keepsTheThreadsInTheOrderOfTheirLastVisit() {
        var journey = journey("a", "b", "a", "c")
        #expect(journey.recent.map(\.threadID) == ["c", "a", "b"])
        journey.go(to: 1)
        #expect(journey.recent.map(\.threadID) == ["b", "c", "a"])
    }
}

@MainActor
struct JourneyPlacesTests {
    private func thread(_ id: String) -> ThreadReference {
        ThreadReference(profileID: "s", threadID: id, projectID: "p")
    }

    private func visit(_ id: String, in places: AppPlaces) {
        places.open(thread(id))
        places.noteStop()
    }

    @Test func bringsTheTabAlong() {
        let places = AppPlaces(tab: .work)
        places.isStacked = false
        visit("a", in: places)
        places.choose(.projects)
        visit("b", in: places)
        places.go(.back)
        places.noteStop()
        #expect(places.tab == .work && places.thread == thread("a"))
        places.go(.forward)
        #expect(places.tab == .projects && places.thread == thread("b"))
    }

    @Test func closesThePageFirst() {
        let places = AppPlaces(tab: .work)
        visit("a", in: places)
        visit("b", in: places)
        places.page = "/settings"
        places.go(.back)
        #expect(places.page == nil && places.thread == thread("b"))
        places.go(.back)
        #expect(places.thread == thread("a"))
    }

    @Test func choosesWhatAThreadWaitsWithInTheInbox() {
        let places = AppPlaces(tab: .inbox)
        var waiting: Set = ["a"]
        places.chooseInInbox = { $0.thread.map { waiting.contains($0.threadID) } ?? false }
        places.putBesideInbox(thread("a"))
        places.noteStop()
        places.reveal(thread("b"), isCoordinator: false)
        places.noteStop()
        places.go(.back)
        #expect(places.tab == .inbox && places.thread == thread("a"))

        // Once it's answered, the thread is in the lists, and the way goes on from there.
        places.go(.forward)
        waiting = []
        places.go(.back)
        places.noteStop()
        #expect(places.tab == .work && places.thread == thread("a"))
        #expect(places.ways(.forward).count == 1)
    }

    @Test func leadsBackToTheInboxItBeganIn() {
        let places = AppPlaces()
        places.isStacked = false
        places.answersInThreads = true
        places.chooseInInbox = { _ in true }
        places.putBesideInbox(thread("a"))
        places.noteStop()
        #expect(places.ways(.back).isEmpty)
        // The list takes along what's beside the Inbox.
        places.choose(.search)
        places.noteStop()
        #expect(places.thread == thread("a") && places.ways(.back).count == 1)
        places.go(.back)
        places.noteStop()
        #expect(places.tab == .inbox && places.thread == thread("a"))
        #expect(places.ways(.back).isEmpty)
    }

    @Test func leadsFromACardToItsThreadAndBack() {
        let places = AppPlaces(tab: .work)
        places.isStacked = false
        var waiting: Set = ["a"]
        places.chooseInInbox = { $0.thread.map { waiting.contains($0.threadID) } ?? false }
        places.cardInInbox = thread("a")
        visit("a", in: places)
        places.showInbox(first: thread("a"))
        places.noteStop()
        #expect(places.tab == .inbox && places.thread == nil)
        visit("a", in: places)
        places.go(.back)
        places.noteStop()
        #expect(places.tab == .inbox && places.thread == nil, "It isn't back at the card")
        places.go(.back)
        places.noteStop()
        #expect(places.tab == .work && places.thread == thread("a"))
        places.go(.forward)
        places.noteStop()
        #expect(places.tab == .inbox && places.thread == nil)

        // Once it's answered, there's no card to go to.
        places.go(.back)
        waiting = []
        places.go(.forward)
        #expect(places.tab == .work && places.thread == thread("a"))
    }

    @Test func leadsBackToTheInboxWithNothingWaiting() {
        let places = AppPlaces()
        places.isStacked = false
        places.noteStop()
        #expect(places.ways(.back).isEmpty)
        // From what's up next there.
        visit("a", in: places)
        places.choose(.work)
        visit("b", in: places)
        places.go(to: places.ways(.back).last ?? -1)
        places.noteStop()
        #expect(places.tab == .inbox && places.thread == nil)
        #expect(places.ways(.back).isEmpty && places.ways(.forward).count == 2)
        places.go(.forward)
        places.noteStop()
        #expect(places.thread == thread("a"))
        places.go(.back)
        places.noteStop()
        #expect(places.tab == .inbox && places.thread == nil)
    }

    @Test(arguments: [false, true])
    func addsNoStepForWhatComesToTheFrontOfAnEmptyInbox(answersInThreads: Bool) {
        let places = AppPlaces()
        places.isStacked = false
        places.answersInThreads = answersInThreads
        places.chooseInInbox = { _ in true }
        places.noteStop()
        places.tab = .work
        visit("b", in: places)
        // Something waits by the time the person is back.
        if answersInThreads {
            places.putBesideInbox(thread("a"))
        } else {
            places.cardInInbox = thread("a")
        }
        places.go(.back)
        places.noteStop()
        #expect(places.tab == .inbox && places.stop?.thread == thread("a"))
        #expect(places.ways(.back).isEmpty)
        places.go(.forward)
        #expect(places.tab == .work && places.thread == thread("b"))
    }

    @Test func remembersWhichOfAThreadsCardsWasInFront() {
        let places = AppPlaces()
        places.isStacked = false
        var asked: [String?] = []
        places.chooseInInbox = { asked.append($0.entry); return true }
        places.cardInInbox = thread("a")
        for entry in ["first", "second"] {
            places.entryInInbox = entry
            places.noteStop()
        }
        places.tab = .work
        visit("b", in: places)
        places.go(.back)
        #expect(places.tab == .inbox && asked == ["second"])
    }

    @Test func leadsBackToTheLooseEnds() {
        let places = AppPlaces()
        places.isStacked = false
        var asked: [ThreadReference?] = []
        var isWaiting = true
        places.chooseInInbox = { asked.append($0.thread); return isWaiting }
        places.hasLooseEnds = true
        places.noteStop()
        places.tab = .work
        visit("b", in: places)
        places.go(.back)
        places.noteStop()
        #expect(places.tab == .inbox && places.thread == nil && asked == [nil])
        places.go(.forward)
        places.noteStop()
        // Once they're done, the Inbox is still there.
        isWaiting = false
        places.hasLooseEnds = false
        places.go(.back)
        #expect(places.tab == .inbox && places.thread == nil && places.journey.here == .inbox)
    }

    @Test func remembersTheLastThreadsAfterALaunch() {
        let places = AppPlaces(tab: .work)
        visit("a", in: places)
        visit("b", in: places)
        let next = AppPlaces(kept: places.kept(for: "s"), for: "s")
        #expect(next.journey.recent.map(\.threadID) == ["b", "a"])
        #expect(next.ways(.back).isEmpty)
    }
}
