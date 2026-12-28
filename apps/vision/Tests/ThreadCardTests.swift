import Foundation
import Testing

@testable import BBVision

@MainActor
struct ThreadCardTests {
    private let shell = WebShell(
        profile: ServerProfile(
            id: "p", label: "P", serverURL: URL(string: "http://card.example.test")!,
            mode: .direct),
        path: "/threads/a",
        model: AppModel(
            defaults: UserDefaults(suiteName: "ThreadCardTests")!,
            credentials: CredentialStore(service: "ThreadCardTests")),
        style: PageStyle(usesGlass: false))

    /// A tap on a mention did nothing until the list was there.
    @Test func opensAThreadTheListDoesNotHaveYet() {
        #expect(!shell.model.board.hasLoaded)
        shell.open(threadID: "b", message: 4)
        #expect(shell.path == "/threads/b")
    }

    /// The tray opens a thread with its card, before the page has got there.
    @Test func asksForTheCardOfOneThreadOnly() {
        shell.open(.init(path: "/threads/b", showsCard: true))
        #expect(shell.path == "/threads/b" && shell.isShowingCard)

        shell.open("/threads/a")
        #expect(!shell.isShowingCard)
        shell.open("/threads/b")
        #expect(!shell.isShowingCard, "It comes back on its own")

        // As when the thread is there already.
        shell.open(.init(path: "/threads/b", showsCard: true))
        #expect(shell.isShowingCard)
        shell.open(.init(path: "/"))
        #expect(!shell.isShowingCard)
    }
}
