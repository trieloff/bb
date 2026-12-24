import Foundation
import Testing

@testable import BBVision

@MainActor
struct ThreadCardTests {
    /// The tray opens a thread with its card, before the page has got there.
    @Test func asksForTheCardOfOneThreadOnly() {
        let model = AppModel(
            defaults: UserDefaults(suiteName: "ThreadCardTests")!,
            credentials: CredentialStore(service: "ThreadCardTests"))
        let shell = WebShell(
            profile: ServerProfile(
                id: "p", label: "P", serverURL: URL(string: "http://card.example.test")!,
                mode: .direct),
            path: "/threads/a", model: model, style: PageStyle(usesGlass: false), textScale: 1)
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
