import SwiftUI

/// What the page has to say in passing: its short notices, and the cards it
/// puts above the message box. notices.js reads them and presses their buttons,
/// unseen, while the app shows its own.
@MainActor
@Observable
final class PageNotices {
    typealias Item = PageDialog.Item

    struct State: Decodable, Equatable, Sendable {
        let toasts: [Notice]
        /// What it says of the thread this one belongs to.
        let parent: Parent?
        let cards: [Notice]
        /// Where the cards go in the page, if it has no message box they'd
        /// stand on.
        let frame: PageConversation.State.Frame?

        static let nothing = State(toasts: [], parent: nil, cards: [], frame: nil)
    }

    struct Notice: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        var title: String
        let message: String?
        /// The name of one of bb's icons, which also tells how serious it is.
        var icon: String?
        /// Whether something can't go on without the person.
        let isAlert: Bool?
        /// What opens the rest of it, if there is more.
        let toggle: String?
        let isOpen: Bool?
        let items: [Item]?
        var actions: [Item]
        let dismiss: String?
    }

    /// A button of the page's, the only one of those that say something about the
    /// thread: its changes and pull requests have places of the app's own.
    struct Parent: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        /// Such as "Parent Plan the release".
        let title: String
        let name: String
        /// Whether what it has to tell is open.
        let isOpen: Bool
        let items: [Item]
    }

    private(set) var state = State.nothing
    /// What a thread that's done with is called here.
    @ObservationIgnored var ending: () -> Ending = { .archived }

    /// Those of the page in the app's words.
    var cards: [Notice] { state.cards.map { $0.told(ending()) } }
    var toasts: [Notice] { state.toasts.map { $0.told(ending()) } }

    /// Calls a function of notices.js.
    @ObservationIgnored var page: ((_ function: String, _ arguments: [Any]) -> Void)?
    /// A button's menu opens from there.
    @ObservationIgnored var onOpenMenu: ((CGRect) -> Void)?

    var parent: Parent? { state.parent }
    /// The same while it shows what it has to tell.
    var open: Parent? { parent.flatMap { $0.isOpen && !$0.items.isEmpty ? $0 : nil } }

    func receive(_ next: State) {
        for notice in next.toasts.map({ $0.told(ending()) })
        where !state.toasts.contains(where: { $0.id == notice.id }) {
            AccessibilityNotification.Announcement(
                [notice.title, notice.message].compactMap(\.self).joined(separator: ". ")
            ).post()
        }
        state = next
    }

    func press(_ id: String) { page?("press", [id]) }

    func press(_ item: Item, at frame: CGRect) {
        if item.opensMenu == true { onOpenMenu?(frame) }
        press(item.id)
    }

    /// How high the app's cards are, where they have a place of their own.
    func setHeight(_ height: Double) { page?("setHeight", [height]) }

    /// The page went away.
    func clear() { state = .nothing }
}
