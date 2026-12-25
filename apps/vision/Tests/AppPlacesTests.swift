import Foundation
import Testing

@testable import BBVision

@MainActor
struct AppPlacesFrameTests {
    private func thread(_ id: String) -> ThreadReference {
        ThreadReference(profileID: "s", threadID: id, projectID: "p")
    }

    @Test func eachTabKeepsItsThreadAndHasThePageInTurn() {
        let places = AppPlaces(tab: .active)
        places.open(thread("a"))
        places.choose(.coordinators)
        // The page stays where it was until something else shows it.
        #expect(places.holder == .thread(.active, thread("a")) && places.wanted == nil)
        places.open(thread("b"))
        #expect(places.holder == .thread(.coordinators, thread("b")))
        places.choose(.active)
        #expect(places.holder == .thread(.active, thread("a")))
        #expect(places.wanted == thread("a").path)
    }

    @Test func keepsTheThreadBesideTheListFromTabToTab() {
        let places = AppPlaces(tab: .active)
        places.isStacked = false
        places.answersInThreads = true
        places.open(thread("a"))
        places.follow(thread("b"))
        places.choose(.coordinators)
        #expect(places.path(in: .coordinators) == [thread("a"), thread("b")])
        #expect(places.holder == .thread(.coordinators, thread("b")) && places.wanted == thread("b").path)
        places.open(thread("c"))
        places.askForSearch()
        #expect(places.thread == thread("c"))

        // The Inbox shows what waits, and leaves the others as they were.
        places.putBesideInbox(thread("x"))
        places.choose(.inbox)
        #expect(places.thread == thread("x"))
        places.choose(.active)
        #expect(places.path(in: .active) == [thread("c")])

        places.leave()
        places.choose(.coordinators)
        #expect(places.thread == nil, "One that was closed comes back")
        // With none open before, what was in the Inbox stays.
        places.choose(.inbox)
        places.choose(.active)
        #expect(places.thread == thread("x"))
    }

    @Test func aSheetLeavesTheThreadWhereItWas() {
        let places = AppPlaces(tab: .active)
        places.open(thread("a"))
        places.page = "/"
        places.sheetDidOpen()
        #expect(places.holder == .sheet && places.wanted == "/")
        places.page = nil
        // Going down, it still shows its page.
        #expect(places.holder == .sheet && places.wanted == nil)
        places.sheetDidClose()
        #expect(places.holder == .thread(.active, thread("a")))
        #expect(places.wanted == thread("a").path)
    }

    @Test func aPageWithdrawnBeforeItsSheetOpenedLeavesNothingBehind() {
        let places = AppPlaces(tab: .active)
        places.open(thread("a"))
        places.page = "/settings"
        places.page = nil
        #expect(places.holder == .thread(.active, thread("a")))
    }

    @Test func goesBackAlongTheLinksItCameBy() {
        let places = AppPlaces(tab: .active)
        places.open(thread("a"))
        places.follow(thread("b"))
        places.follow(thread("b"))
        #expect(places.path(in: .active) == [thread("a"), thread("b")])
        places.setPath([thread("a")], in: .active)
        #expect(places.thread == thread("a"))
        places.follow(thread("b"))
        // One chosen from the list has the list behind it.
        places.open(thread("c"))
        #expect(places.path(in: .active) == [thread("c")])
    }

    @Test func aThreadAskedForOpensWhereItIsListed() {
        let places = AppPlaces()
        places.reveal(thread("a"), isCoordinator: false)
        #expect(places.tab == .active && places.thread == thread("a"))
        places.choose(.inbox)
        places.reveal(thread("b"), isCoordinator: true)
        #expect(places.tab == .coordinators && places.thread == thread("b"))
        // One already in the tab stays in it.
        places.reveal(thread("a"), isCoordinator: false)
        #expect(places.tab == .coordinators && places.thread == thread("a"))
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
        places.choose(.active)
        places.putBesideInbox(thread("c"))
        #expect(places.thread == thread("a"), "It shows in another tab")
        places.choose(.inbox)
        #expect(places.thread == thread("c"))
    }

    @Test func keepsAThreadBesideItsListWhenItsTabIsChosenAgain() {
        let places = AppPlaces(tab: .active)
        places.isStacked = false
        places.showsList = false
        places.open(thread("a"))
        places.choose(.active)
        #expect(places.thread == thread("a") && places.showsList)
    }

    @Test func remembersWhetherTheDetailsAreBesideAThread() throws {
        let name = "details-\(UUID().uuidString)"
        let settings = try #require(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name) }
        let places = AppPlaces(tab: .active, settings: settings)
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
        let next = AppPlaces(tab: .active, settings: settings)
        next.hasRoomForDetails = true
        #expect(!next.showsDetails)
        next.showsDetails = true
        #expect(AppPlaces(settings: settings).hasRoomForDetails == false)
        #expect(settings.bool(forKey: "showsDetails"))
    }

    /// Without room beside the thread, a sidebar is there for as long as it's needed.
    @Test func uncoversTheThreadOnceSomethingWasChosen() {
        let places = AppPlaces(tab: .active)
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

    @Test(arguments: [
        // A big iPad that lies, beside the list and without it.
        (CGSize(width: 1010, height: 1000), true), (CGSize(width: 1366, height: 920), true),
        (CGSize(width: 1024, height: 1240), false), (CGSize(width: 834, height: 1080), false),
        (CGSize(width: 700, height: 400), false),
    ])
    func hasRoomForTheDetailsBesideAThread(size: CGSize, hasRoom: Bool) {
        #expect(DetailsPlace.hasRoom(in: size) == hasRoom)
    }

    /// Beside both, the page would be too narrow and lay the panel over the thread.
    @Test func hasRoomForTheDetailsOrThePanel() async throws {
        let name = "panel-\(UUID().uuidString)"
        let settings = try #require(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name) }
        let places = AppPlaces(tab: .active, settings: settings)
        places.open(thread("a"))
        // Over the thread there's no column to give way.
        #expect(await places.openPanel { !$0 })
        #expect(!places.panelHasColumn)

        places.hasRoomForDetails = true
        #expect(
            await places.openPanel { isWidening in
                // The page closes what it had open while it widens.
                places.panelDidChange(isOpen: false)
                return isWidening && places.panelHasColumn
            })
        #expect(places.panelHasColumn && places.showsDetails)
        places.panelDidChange(isOpen: false)
        #expect(!places.panelHasColumn)
        #expect(await !places.openPanel { _ in false })
        #expect(!places.panelHasColumn, "The details stay away for nothing")
        places.panelDidChange(isOpen: true)
        #expect(places.panelHasColumn)
    }

    @Test func comesBackAtTheSameServerOnly() {
        let places = AppPlaces(tab: .coordinators)
        places.open(thread("a"))
        let kept = places.kept(for: "s")
        let same = AppPlaces(kept: kept, for: "s")
        #expect(same.tab == .coordinators && same.thread == thread("a"))
        let other = AppPlaces(kept: kept, for: "other")
        #expect(other.tab == .inbox && other.thread == nil)
        #expect(AppPlaces(kept: "", for: "s").tab == .inbox)
    }

    @Test func sendsAWindowWithoutTabsElsewhere() {
        let places = AppPlaces(tab: .active)
        places.open(thread("a"))
        var visit: AppPlaces.Visit?
        places.goesElsewhere = { visit = $0 }
        places.showInbox(first: thread("a"), entry: "teal")
        #expect(visit == .inbox(first: thread("a"), entry: "teal"))
        #expect(places.tab == .active && places.thread == thread("a"))
    }
}
