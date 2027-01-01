import Foundation
import Testing

@testable import BBVision

@MainActor
struct AppPlacesFrameTests {
    private func thread(_ id: String) -> ThreadReference {
        ThreadReference(profileID: "s", threadID: id, projectID: "p")
    }

    @Test func eachTabKeepsItsThreadAndHasThePageInTurn() {
        let places = AppPlaces(tab: .work)
        places.open(thread("a"))
        places.choose(.projects)
        // The page stays where it was until something else shows it.
        #expect(places.holder == .thread(.work, thread("a")) && places.wanted == nil)
        places.open(thread("b"))
        #expect(places.holder == .thread(.projects, thread("b")))
        places.choose(.work)
        #expect(places.holder == .thread(.work, thread("a")))
        #expect(places.wanted == thread("a").path)
    }

    /// A talk leaves out a question the Inbox has in front.
    @Test func knowsWhichQuestionIsInFront() {
        let places = AppPlaces(tab: .inbox)
        places.entryInInbox = "q1"
        #expect(places.shows("q1") && !places.shows("q2"))
        places.open(thread("a"))
        #expect(!places.shows("q1"), "A thread is over it")
        places.leave()
        places.choose(.work)
        #expect(!places.shows("q1"))
    }

    @Test func keepsTheThreadBesideTheListFromTabToTab() {
        let places = AppPlaces(tab: .work)
        places.isStacked = false
        places.answersInThreads = true
        places.open(thread("a"))
        places.follow(thread("b"))
        places.choose(.projects)
        #expect(places.path(in: .projects) == [thread("a"), thread("b")])
        #expect(places.holder == .thread(.projects, thread("b")) && places.wanted == thread("b").path)
        places.open(thread("c"))
        places.askForSearch()
        #expect(places.thread == thread("c"))

        // The Inbox shows what waits, and leaves the others as they were.
        places.putBesideInbox(thread("x"))
        places.choose(.inbox)
        #expect(places.thread == thread("x"))
        places.choose(.work)
        #expect(places.path(in: .work) == [thread("c")])

        places.leave()
        places.choose(.projects)
        #expect(places.thread == nil, "One that was closed comes back")
        // With none open before, what was in the Inbox stays.
        places.choose(.inbox)
        places.choose(.work)
        #expect(places.thread == thread("x"))
    }

    @Test func flipsASidebarOnceWhileItsKeyIsHeld() {
        let places = AppPlaces(tab: .work)
        let start = ContinuousClock.now
        places.toggle(\.showsList, at: start)
        for tenth in 4...30 { places.toggle(\.showsList, at: start + .milliseconds(100 * tenth)) }
        #expect(!places.showsList)
        places.toggle(\.showsList, at: start + .seconds(4))
        #expect(places.showsList)
    }

    @Test func keepsTheThreadBesideTheOnesFound() {
        let places = AppPlaces(tab: .search)
        places.isStacked = false
        places.open(thread("a"))
        places.putBesideInbox(thread("x"))
        places.choose(.inbox)
        places.search(.snoozed)
        #expect(places.tab == .search && places.scope == .snoozed && places.thread == thread("a"))
        places.choose(.work)
        places.open(thread("b"))
        places.choose(.inbox)
        places.search(.open)
        #expect(places.thread == thread("b"), "Another list was the last")

        // On a phone they'd be behind it.
        places.isStacked = true
        places.search(.snoozed)
        #expect(places.thread == nil)
    }

    @Test func aSheetLeavesTheThreadWhereItWas() {
        let places = AppPlaces(tab: .work)
        places.open(thread("a"))
        places.page = "/"
        places.sheetDidOpen()
        #expect(places.holder == .sheet && places.wanted == "/")
        places.page = nil
        // Going down, it still shows its page.
        #expect(places.holder == .sheet && places.wanted == nil)
        places.sheetDidClose()
        #expect(places.holder == .thread(.work, thread("a")))
        #expect(places.wanted == thread("a").path)
    }

    @Test func aPageWithdrawnBeforeItsSheetOpenedLeavesNothingBehind() {
        let places = AppPlaces(tab: .work)
        places.open(thread("a"))
        places.page = "/settings"
        places.page = nil
        #expect(places.holder == .thread(.work, thread("a")))
    }

    @Test func goesBackAlongTheLinksItCameBy() {
        let places = AppPlaces(tab: .work)
        places.open(thread("a"))
        places.follow(thread("b"))
        places.follow(thread("b"))
        #expect(places.path(in: .work) == [thread("a"), thread("b")])
        places.setPath([thread("a")], in: .work)
        #expect(places.thread == thread("a"))
        places.follow(thread("b"))
        // One chosen from the list has the list behind it.
        places.open(thread("c"))
        #expect(places.path(in: .work) == [thread("c")])
    }

    @Test func aThreadAskedForOpensWhereItIsListed() {
        let places = AppPlaces()
        places.reveal(thread("a"), isCoordinator: false)
        #expect(places.tab == .work && places.thread == thread("a"))
        places.choose(.inbox)
        places.reveal(thread("b"), isCoordinator: true)
        #expect(places.tab == .projects && places.thread == thread("b"))
        // One already in the tab stays in it.
        places.reveal(thread("a"), isCoordinator: false)
        #expect(places.tab == .projects && places.thread == thread("a"))
    }

    @Test func hasAThreadBesideTheInboxWhereThereAreNoCards() {
        let places = AppPlaces()
        places.isStacked = false
        places.answersInThreads = true
        places.putBesideInbox(thread("a"))
        #expect(places.holder == .thread(.inbox, thread("a")) && places.wanted == thread("a").path)
        places.follow(thread("b"))
        places.choose(.inbox)
        #expect(places.path(in: .inbox) == [thread("a")], "It goes back to the one beside the list")
        places.choose(.work)
        places.putBesideInbox(thread("c"))
        #expect(places.thread == thread("a"), "It shows in another tab")
        places.choose(.inbox)
        #expect(places.thread == thread("c"))
    }

    /// Small things have a page, and a thread opened from it would stay in front of it.
    @Test func returnsToAPageFromTheThreadItLedTo() {
        let places = AppPlaces()
        places.isStacked = false
        places.answersInThreads = true
        places.putBesideInbox(nil)
        #expect(!places.isInboxAway)
        places.open(thread("a"))
        #expect(places.isInboxAway && places.thread == thread("a"))
        places.returnToChosen()
        #expect(!places.isInboxAway && places.thread == nil)
        places.open(thread("a"))
        places.choose(.inbox)
        #expect(places.thread == nil, "The tab itself doesn't lead back")
        places.open(thread("a"))
        places.showInbox(first: thread("a"))
        #expect(places.thread == nil, "The thread covers what it waits for")
    }

    /// As on a Mac: a card beside the list, and its thread over that.
    @Test func returnsToTheCardFromItsThread() {
        let places = AppPlaces()
        places.isStacked = false
        #expect(!places.isInboxAway)
        places.open(thread("a"))
        #expect(places.isInboxAway)
        places.returnToChosen()
        #expect(!places.isInboxAway && places.thread == nil)
        places.open(thread("a"))
        places.follow(thread("b"))
        places.showInbox(first: thread("a"))
        #expect(places.path(in: .inbox).isEmpty)
    }

    /// Later it was the keyboard or a link that opened a sheet, and that button isn't meant.
    @Test func knowsWhichButtonASheetComesFromOnlyForAMoment() throws {
        let places = AppPlaces(tab: .projects)
        let now = ContinuousClock.now
        places.press(.new, at: now)
        let press = try #require(places.pressed)
        #expect(press.spot == BarSpot(tab: .projects, button: .new))
        #expect(press.isFresh(at: now + .seconds(1)) && !press.isFresh(at: now + .seconds(3)))
        // Beside its list, sheets stand in the middle of the window.
        places.isStacked = false
        places.press(.settings)
        #expect(places.pressed == nil)
    }

    /// Any other way to the same thread has it slide.
    @Test func knowsACardOnlyWhileItsThreadIsOnTheWay() {
        let places = AppPlaces(tab: .projects)
        places.open(thread("a"))
        #expect(places.card == nil, "Its row was tapped")
        places.noteCard("a")
        #expect(places.card == "a")
        places.follow(thread("b"))
        #expect(places.card == "a", "The way back leads through it")
        places.setPath([thread("a")], in: .projects)
        #expect(places.card == "a")
        places.leave()
        #expect(places.card == nil)
        places.isStacked = false
        places.open(thread("a"))
        places.noteCard("a")
        #expect(places.card == nil, "Beside its list a thread doesn't grow")
    }

    @Test func keepsAThreadBesideItsListWhenItsTabIsChosenAgain() {
        let places = AppPlaces(tab: .work)
        places.isStacked = false
        places.showsList = false
        places.open(thread("a"))
        places.choose(.work)
        #expect(places.thread == thread("a") && places.showsList)
    }

    @Test func remembersWhetherTheDetailsAreBesideAThread() throws {
        let name = "details-\(UUID().uuidString)"
        let settings = try #require(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name) }
        let places = AppPlaces(tab: .work, settings: settings)
        places.open(thread("a"))
        // Over the thread they only show when asked for, and not for long.
        #expect(!places.showsDetails)
        places.showsDetails = true
        places.leave()
        #expect(!places.showsDetails)

        places.hasRoomForDetails = true
        #expect(places.showsDetails)
        places.open(thread("a"))
        places.showsDetails = false
        places.hasRoomForDetails = false
        places.showsDetails = true
        places.hasRoomForDetails = true
        #expect(!places.showsDetails)
        let next = AppPlaces(tab: .work, settings: settings)
        next.hasRoomForDetails = true
        #expect(!next.showsDetails)
        next.showsDetails = true
        #expect(AppPlaces(settings: settings).hasRoomForDetails == false)
        #expect(settings.bool(forKey: "showsDetails"))
    }

    /// Without room beside the thread, a sidebar is there for as long as it's needed.
    @Test func uncoversTheThreadOnceSomethingWasChosen() {
        let places = AppPlaces(tab: .work)
        places.isStacked = false
        places.floatSidebars(beside: false)
        #expect(places.coversThread && places.showsList, "There's nothing else to see")
        places.open(thread("a"))
        #expect(!places.showsList)
        places.showsDetails = true
        places.showsList = true
        #expect(!places.showsDetails, "There's room for one")
        places.showsDetails = true
        #expect(!places.showsList)
        places.uncoverThread()
        #expect(!places.showsList && !places.showsDetails)
        places.leave()
        #expect(places.showsList)

        // Turned on its side, both are as they were left there.
        places.open(thread("a"))
        places.floatSidebars(beside: true)
        #expect(places.showsList && places.showsDetails)
        places.open(thread("b"))
        #expect(places.showsList)
    }

    /// An open iPhone Duo has its tabs below the page, so a tap on one is for its list.
    @Test func laysTheListOverThePageOfAnUprightDuo() {
        let places = AppPlaces(tab: .work)
        places.isStacked = false
        places.putList(.over)
        #expect(places.showsList, "There's nothing else to see")
        places.open(thread("a"))
        #expect(!places.showsList)
        places.choose(.projects)
        #expect(places.showsList && places.thread == thread("a"))
        places.showsDetails = true
        #expect(!places.showsList, "There's room for one")
        places.leave()
        #expect(places.showsList)

        // Turned on its side, the list is as it was left there.
        places.open(thread("a"))
        places.putList(.beside)
        #expect(places.showsList)
        places.open(thread("b"))
        #expect(places.showsList)
        places.showsList = false
        places.putList(.over)
        places.showsList = true
        places.putList(.folded)
        #expect(!places.showsList)
        places.dockSidebars()
        #expect(places.listPlace == nil && !places.coversThread)
    }

    /// The flat half has the talk, so the list comes over the upper one.
    @Test func laysTheListOverThePageAboveATalk() {
        let places = AppPlaces(tab: .inbox)
        places.isStacked = false
        places.putList(.folded)
        places.keepsList = false
        places.hasTalkBelow = true
        places.putList(.over)
        #expect(!places.showsList, "It covers the card")
        places.showsList = true
        places.open(thread("a"))
        #expect(!places.showsList)
        places.hasTalkBelow = false
        places.putList(.folded)
        #expect(!places.showsList && !places.coversThread)
    }

    /// As the window turns, the system hides lists that have room, and shows others.
    @Test func hidesAListOnlyIfThePersonDoes() {
        let places = AppPlaces(tab: .work)
        places.isStacked = false
        places.putList(.beside)
        places.isTurning = true
        places.systemShows(false, in: .work)
        #expect(places.showsList)
        places.isTurning = false
        places.systemShows(false, in: .inbox)
        #expect(places.showsList, "That one is out of view")
        places.systemShows(false, in: .work)
        #expect(!places.showsList)
    }

    /// Above a talk, the system closed the list of each tab one went to.
    @Test func leavesTheListOfATabThatHasJustComeIntoView() {
        let places = AppPlaces(tab: .work)
        places.isStacked = false
        places.putList(.over)
        places.settledTab = .work
        places.choose(.projects)
        places.systemShows(false, in: .projects)
        #expect(places.showsList)
        places.settledTab = .projects
        places.systemShows(false, in: .projects)
        #expect(!places.showsList)
    }

    #if os(visionOS)
        @Test(arguments: [
            (CGSize(width: 1010, height: 1000), true), (CGSize(width: 1366, height: 920), true),
            (CGSize(width: 1024, height: 1240), false), (CGSize(width: 700, height: 400), false),
        ])
        func hasRoomForTheDetailsBesideAThread(size: CGSize, hasRoom: Bool) {
            #expect(DetailsPlace.hasRoom(in: size) == hasRoom)
        }
    #endif

    @Test func comesBackAtTheSameServerOnly() {
        let places = AppPlaces(tab: .projects)
        places.open(thread("a"))
        let kept = places.kept(for: "s")
        let same = AppPlaces(kept: kept, for: "s")
        #expect(same.tab == .projects && same.thread == thread("a"))
        let other = AppPlaces(kept: kept, for: "other")
        #expect(other.tab == .inbox && other.thread == nil)
        #expect(AppPlaces(kept: "", for: "s").tab == .inbox)
    }

    @Test func sendsAWindowWithoutTabsElsewhere() {
        let places = AppPlaces(tab: .work)
        places.open(thread("a"))
        var visit: AppPlaces.Visit?
        places.goesElsewhere = { visit = $0 }
        places.showInbox(first: thread("a"), entry: "teal")
        #expect(visit == .inbox(first: thread("a"), entry: "teal"))
        #expect(places.tab == .work && places.thread == thread("a"))
    }
}

/// A Mac's sidebar has the field above all four places.
@MainActor
struct SearchPlacesTests {
    private func thread(_ id: String) -> ThreadReference {
        ThreadReference(profileID: "s", threadID: id, projectID: "p")
    }

    private func places(_ tab: AppTab) -> AppPlaces {
        let places = AppPlaces(tab: tab)
        places.isStacked = false
        return places
    }

    @Test(arguments: [AppTab.inbox, .work, .projects, .search])
    func leadsBackToWhereItBegan(tab: AppTab) {
        let places = places(tab)
        places.beginSearch()
        #expect(places.tab == .search)
        places.endSearch()
        #expect(places.tab == tab && places.searchedFrom == nil)
    }

    @Test func staysWhereThePersonWentMeanwhile() {
        let places = places(.inbox)
        places.beginSearch()
        places.choose(.work)
        places.endSearch()
        #expect(places.tab == .work)

        places.beginSearch()
        places.choose(.search)
        places.endSearch()
        #expect(places.tab == .search, "All Threads was chosen")
    }

    @Test func keepsTheThreadThatWasFound() {
        let work = places(.work)
        work.beginSearch()
        work.open(thread("a"))
        work.endSearch()
        #expect(work.tab == .work && work.thread == thread("a"))

        let inbox = places(.inbox)
        inbox.beginSearch()
        inbox.open(thread("a"))
        inbox.follow(thread("b"))
        inbox.noteStop()
        inbox.endSearch()
        inbox.noteStop()
        #expect(inbox.tab == .inbox && inbox.path(in: .inbox) == [thread("a"), thread("b")])
        #expect(inbox.hasFoundInInbox && inbox.journey.stops.count == 1)
        // Its card comes back once that's closed.
        inbox.leave()
        #expect(!inbox.hasFoundInInbox)
    }

    /// The Inbox had its card in front, not the thread beside the last list.
    @Test func leavesTheInboxAsItWas() {
        let places = places(.work)
        places.open(thread("a"))
        places.choose(.inbox)
        places.beginSearch()
        #expect(places.thread == thread("a"))
        places.endSearch()
        #expect(places.tab == .inbox && places.thread == nil)
    }
}
