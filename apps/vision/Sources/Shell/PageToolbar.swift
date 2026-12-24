import SwiftUI

/// The buttons a page asks the app to show, as toolbar.js reports them.
@MainActor
@Observable
final class PageToolbar {
    /// Buttons plugins offered with `bb.native.toolbar.set`.
    private(set) var items: [Item] = []
    /// How loud what a button stands for is, by its id.
    private(set) var levels: [String: Double] = [:]
    /// The page's own header, or nil while there's none to speak of.
    private(set) var header: Header?

    struct Item: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let title: String
        /// The name of one of bb's icons.
        let icon: String?
        /// The name of one of the system's symbols, preferred over `icon`.
        let symbol: String?
        let isOn: Bool
        let isDisabled: Bool
        let isDestructive: Bool
        /// Whether the page shows the title and not only an icon.
        let hasLabel: Bool
        var menu: [Item]?

        var image: String {
            if let symbol, UIImage(systemName: symbol) != nil { return symbol }
            return PageMenuIcon.symbol(for: icon) ?? "puzzlepiece.extension"
        }
    }

    struct Header: Decodable, Equatable, Sendable {
        struct Panel: Decodable, Equatable, Sendable { let isOpen: Bool }
        let title: String
        /// Whether a bar can show all of it, so that the page needn't.
        let isSimple: Bool
        /// Whether it has the menu of what can be done with the thread.
        let hasMenu: Bool
        let items: [Item]
        /// The panel on the right; nil for a page without one.
        let panel: Panel?
    }

    func receive(_ message: PageMessage) {
        switch message {
        case .items(let items):
            self.items = items
            levels = levels.filter { id, _ in items.contains { $0.id == id } }
        case .level(let id, let level):
            levels[id] = level
        case .header(let header):
            self.header = header
        case .sidebar, .places, .sections, .theme, .composer, .draft, .conversation, .context,
            .dialog, .notices, .home, .card, .talk, .talkLevels:
            break
        }
    }

    /// The page went away, and its buttons with it.
    func clear() {
        items = []
        levels = [:]
        header = nil
    }
}
