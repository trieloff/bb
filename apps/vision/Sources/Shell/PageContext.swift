import SwiftUI

/// What the page knows about a thread beside its messages: its changes, pull
/// requests, related threads and what plugins add. context.js reports it, and
/// the page keeps its own card of it, unseen.
@MainActor
@Observable
final class PageContext {
    struct State: Decodable, Equatable, Sendable {
        /// Whether it stays beside the messages, rather than open from the bar.
        let isPinned: Bool
        /// Whether something else of the page's lies over it.
        let isCovered: Bool
        /// Where it goes in the page, and how high it may get.
        let frame: PageConversation.State.Frame
        let sections: [Section]
    }

    struct Section: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        /// Nil for what belongs to the thread as a whole.
        let title: String?
        let count: String?
        /// What folds it; nil if it doesn't fold.
        let toggleID: String?
        let isCollapsed: Bool
        let actions: [Action]
        var rows: [Row]

        /// With only the rows that are left; nil if there's nothing left to show.
        func without(_ isKnown: (Row) -> Bool) -> Section? {
            var section = self
            section.rows.removeAll(where: isKnown)
            return section.rows.isEmpty && (!rows.isEmpty || !isCollapsed) ? nil : section
        }
    }

    struct Row: Decodable, Equatable, Identifiable, Sendable {
        struct Toggle: Decodable, Equatable, Sendable {
            let id, title: String
            let isOn, isDisabled: Bool
        }
        let id: String
        let title: String
        /// Empty for a picture without a name.
        let icon: String?
        /// What the page has at its end, such as "+12 −3".
        let detail: String?
        let isPressable, isDisabled: Bool
        /// For the row that shows the rest of a long list: whether it does.
        let isExpanded: Bool?
        let toggle: Toggle?
        let actions: [Action]
    }

    struct Action: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let title: String
        let icon: String?
        let isDisabled: Bool
        /// Whether the page shows its title.
        let hasLabel: Bool
    }

    private(set) var state: State?
    /// The button in the bar that opens it, in the window.
    var button = CGRect.zero

    /// Calls a function of context.js.
    @ObservationIgnored var page: ((_ function: String, _ arguments: [Any]) -> Void)?
    /// A button's menu opens from there.
    @ObservationIgnored var onOpenMenu: ((CGRect) -> Void)?

    /// What stays beside the messages.
    var pinned: State? { state.flatMap { $0.isPinned && !$0.isCovered ? $0 : nil } }
    /// What the person opened from the bar.
    var opened: State? { state.flatMap { $0.isPinned ? nil : $0 } }

    func receive(_ state: State?) { self.state = state }

    func press(_ id: String) { page?("press", [id]) }

    func press(_ action: Action, at frame: CGRect) {
        onOpenMenu?(frame)
        press(action.id)
    }

    func close() {
        guard opened != nil else { return }
        state = nil
        page?("close", [])
    }

    /// The page went away.
    func clear() { state = nil }
}
