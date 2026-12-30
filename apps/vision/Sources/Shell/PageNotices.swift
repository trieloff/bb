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
        let chips: [Chip]
        let cards: [Notice]
        /// Where the cards go in the page, if it has no message box they'd
        /// stand on.
        let frame: PageConversation.State.Frame?

        static let nothing = State(toasts: [], chips: [], cards: [], frame: nil)
        var hasCards: Bool { !chips.isEmpty || !cards.isEmpty }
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

    /// Something about the thread in a word or two, such as how many lines it
    /// changed.
    struct Chip: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let title: String
        /// Nil for a button that only has a menu.
        let label: String?
        /// The title of the thread this one belongs to, if it's that.
        let brief: String?
        let icon: String?
        let isDisabled, opensMenu: Bool
        /// Whether what it has to tell is open; nil if it does something else.
        let isOpen: Bool?
        let items: [Item]
    }

    private(set) var state = State.nothing
    /// What a thread that's done with is called here.
    @ObservationIgnored var ending: () -> Ending = { .archived }

    /// Those of the page in the app's words.
    var cards: [Notice] { state.cards.map { $0.told(ending()) } }
    var toasts: [Notice] { state.toasts.map { $0.told(ending()) } }
    /// Where in the window each chip is.
    var frames: [Chip.ID: CGRect] = [:]

    /// Calls a function of notices.js.
    @ObservationIgnored var page: ((_ function: String, _ arguments: [Any]) -> Void)?
    /// A button's menu opens from there.
    @ObservationIgnored var onOpenMenu: ((CGRect) -> Void)?

    /// The one for the thread this one belongs to.
    var parent: Chip? { state.chips.first { $0.brief != nil } }
    /// The one that shows what it has to tell.
    var open: Chip? { state.chips.first { $0.isOpen == true && !$0.items.isEmpty } }

    func receive(_ next: State) {
        for notice in next.toasts.map({ $0.told(ending()) })
        where !state.toasts.contains(where: { $0.id == notice.id }) {
            AccessibilityNotification.Announcement(
                [notice.title, notice.message].compactMap(\.self).joined(separator: ". ")
            ).post()
        }
        state = next
        frames = frames.filter { id, _ in next.chips.contains { $0.id == id } }
    }

    func press(_ id: String) { page?("press", [id]) }

    func press(_ item: Item, at frame: CGRect) {
        if item.opensMenu == true { onOpenMenu?(frame) }
        press(item.id)
    }

    func press(_ chip: Chip) {
        if chip.opensMenu { onOpenMenu?(frames[chip.id] ?? .zero) }
        press(chip.id)
    }

    /// How high the app's cards are, where they have a place of their own.
    func setHeight(_ height: Double) { page?("setHeight", [height]) }

    /// The page went away.
    func clear() { state = .nothing }
}
