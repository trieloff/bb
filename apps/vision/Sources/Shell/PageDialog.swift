import SwiftUI

/// A dialog of the page's, such as the one for a thread's new name. dialogs.js
/// reads it and works it, unseen, while the app shows one of its own.
struct PageDialog: Decodable, Equatable, Identifiable, Sendable {
    struct Item: Decodable, Equatable, Identifiable, Sendable {
        enum Kind: String, Decodable, Sendable {
            case words, text, choice, toggle, option, row, button
            /// Where a list of folders is: a way up, the folders above and what
            /// can be done there.
            case path
        }

        struct Option: Decodable, Equatable, Identifiable, Sendable {
            let value, title: String
            let isDisabled: Bool
            var id: String { value }
        }

        let kind: Kind
        let id: String
        let title: String
        let icon: String?
        let isDisabled: Bool?
        /// Words that say what's wrong.
        let isError: Bool?
        /// What's written in a field or chosen, or what a button says beside its
        /// name.
        let value: String?
        let placeholder: String?
        /// What a field is for, by its HTML type; "multiline" for a text area.
        let input: String?
        let min, max: String?
        let options: [Option]?
        let isOn: Bool?
        let isDestructive, opensMenu, isMain, isIcon: Bool?
        let up: [Item]?
        let crumbs, actions: [Item]?
    }

    let id: String
    let title: String
    let message: String?
    let items: [Item]
    /// The buttons at its end.
    let actions: [Item]

    /// What closes it without doing anything.
    var cancel: Item? { actions.first { ["Cancel", "Close"].contains($0.title) } }
    /// What it's for.
    var main: Item? {
        let others = actions.filter { $0.id != cancel?.id }
        return others.last { $0.isMain == true || $0.isDestructive == true } ?? others.last
    }

    /// What a button says: only what it does if the title has the rest already.
    func label(of action: Item) -> String {
        guard title.trimmingCharacters(in: ["?"]) == action.title else { return action.title }
        return action.title.split(separator: " ").first.map(String.init) ?? action.title
    }

    /// The only field, if there's no more to it than one.
    var field: Item? {
        let controls = items.filter { $0.kind != .words }
        guard controls.count == 1, controls[0].kind == .text,
            ["text", "email", "url"].contains(controls[0].input)
        else { return nil }
        return controls[0]
    }

    /// All it says.
    var words: String {
        ([message] + items.filter { $0.kind == .words }.map(\.title)).compactMap(\.self)
            .joined(separator: "\n")
    }

    /// Whether the system's alert has room for it.
    var fitsAlert: Bool {
        let controls = items.filter { $0.kind != .words }
        return (controls.isEmpty || field != nil) && actions.count <= 3 && words.count <= 280
            && (actions.isEmpty || main?.isDisabled != true)
    }

    var hasError: Bool { items.contains { $0.isError == true } }
}

/// The page's dialog that's open, and what the person does with it.
@MainActor
@Observable
final class PageDialogs {
    /// Calls a function of dialogs.js.
    @ObservationIgnored var page: ((_ function: String, _ arguments: [Any]) -> Void)?
    /// The next menu of the page's opens from this view.
    @ObservationIgnored var onOpenMenu: ((UIView) -> Void)?

    private var current: PageDialog?
    private var isAlert = false
    /// The person has answered, and the page is about to close it.
    private var isAnswered = false
    @ObservationIgnored private var patience: Task<Void, Never>?

    /// One the system's alert shows.
    var alert: PageDialog? { isAlert && !isAnswered ? current : nil }
    /// One that takes a sheet.
    var sheet: PageDialog? { isAlert || isAnswered ? nil : current }

    /// Whether the page asks anything.
    var isOpen: Bool { current != nil }

    func receive(_ next: PageDialog?) {
        if next?.id != current?.id {
            isAnswered = false
            isAlert = next?.fitsAlert == true
        } else if let next {
            if !next.fitsAlert { isAlert = false }
            // The page had something against the answer.
            if next.hasError, next != current { isAnswered = false }
        }
        current = next
    }

    func type(_ value: String, into item: PageDialog.Item) { page?("type", [item.id, value]) }

    func enter(_ item: PageDialog.Item) { page?("enter", [item.id]) }

    func press(_ item: PageDialog.Item) { page?("press", [item.id]) }

    func openMenu(_ item: PageDialog.Item, from view: UIView) {
        onOpenMenu?(view)
        page?("open", [item.id])
    }

    /// Answers an alert, which goes away by itself.
    func answer(_ item: PageDialog.Item, writing text: String, in field: PageDialog.Item?) {
        guard !isAnswered else { return }
        leave()
        page?("press", field.map { [item.id, [$0.id: text]] } ?? [item.id])
    }

    /// Closes the page's too.
    func dismiss(_ dialog: PageDialog) {
        guard current?.id == dialog.id, !isAnswered else { return }
        leave()
        page?("dismiss", [dialog.id])
    }

    /// The page went away.
    func clear() {
        patience?.cancel()
        receive(nil)
    }

    private func leave() {
        isAnswered = true
        let id = current?.id
        patience?.cancel()
        patience = Task {
            try? await Task.sleep(for: .seconds(4))
            // It's still there, so the person has to know.
            if !Task.isCancelled, current?.id == id { isAnswered = false }
        }
    }
}
