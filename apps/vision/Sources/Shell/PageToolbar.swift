import SwiftUI

/// The buttons a page asks the app to show, as toolbar.js reports them.
@MainActor
@Observable
final class PageToolbar {
    /// Buttons plugins offered with `bb.native.toolbar.set`.
    private(set) var items: [Item] = []
    /// Those of the last time, which the page hasn't offered yet. They have their places from the
    /// start: a bar that gets one later moves the others.
    private(set) var expected: Set<String> = []
    /// How loud what a button stands for is, by its id.
    private(set) var levels: [String: Double] = [:]
    /// The page's own header, or nil while there's none to speak of.
    private(set) var header: Header?

    struct Item: Codable, Equatable, Identifiable, Sendable {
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

    /// Pressed before the page was there for it.
    struct Press: Equatable {
        let id: String
        let choice: String?
    }

    /// Runs what was pressed too early.
    @ObservationIgnored var onLatePress: (Press) -> Void = { _ in }
    @ObservationIgnored private var early: Press?
    @ObservationIgnored private var hasGivenUp = false
    @ObservationIgnored private let memory: UserDefaults?
    @ObservationIgnored private let key: String

    init(server: String = "", memory: UserDefaults? = nil) {
        (self.memory, key) = (memory, Self.key(of: server))
        recall()
    }

    private static func key(of server: String) -> String { "toolbarItems.\(server)" }

    static func forget(_ server: String, in memory: UserDefaults) { memory.removeObject(forKey: key(of: server)) }

    private var remembered: [Item] {
        memory?.data(forKey: key).flatMap { try? JSONDecoder().decode([Item].self, from: $0) } ?? []
    }

    private func recall() {
        items = remembered
        expected = Set(items.map(\.id))
        hasGivenUp = false
        early = nil
    }

    private func take(_ offered: [Item]) {
        let before = remembered
        let known = Dictionary(offered.map { ($0.id, $0) }) { $1 }
        expected.subtract(known.keys)
        // In the order they had, and new ones after them.
        let kept = before.compactMap { known[$0.id] ?? (expected.contains($0.id) ? $0 : nil) }
        items = kept + offered.filter { item in !before.contains { $0.id == item.id } }
        remember(before)
        if let press = early, known[press.id] != nil {
            early = nil
            onLatePress(press)
        }
    }

    /// As they are when nothing goes on.
    private func remember(_ before: [Item]) {
        guard let memory else { return }
        let plain = items.compactMap { item in
            item.isOn || item.isDisabled || item.isDestructive ? before.first { $0.id == item.id } : item
        }
        if plain != before { memory.set(try? JSONEncoder().encode(plain), forKey: key) }
    }

    /// The page had its time. What it didn't offer isn't there any more.
    func giveUp() {
        guard !hasGivenUp else { return }
        hasGivenUp = true
        early = nil
        guard !expected.isEmpty else { return }
        let before = remembered
        items.removeAll { expected.contains($0.id) }
        expected = []
        remember(before)
    }

    /// Whether it has to wait for the page.
    func waits(_ item: Item, choice: Item?) -> Bool {
        guard expected.contains(item.id) else { return false }
        early = Press(id: item.id, choice: choice?.id)
        return true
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
            take(items)
            levels = levels.filter { id, _ in items.contains { $0.id == id } }
        case .level(let id, let level):
            levels[id] = level
        case .header(let header):
            self.header = header
        case .sidebar, .places, .sections, .theme, .box, .draft, .conversation, .dialog,
            .notices, .card, .talk, .talkLevels:
            break
        }
    }

    /// The page went away. Its buttons wait for the next one.
    func clear() {
        recall()
        levels = [:]
        header = nil
    }
}
