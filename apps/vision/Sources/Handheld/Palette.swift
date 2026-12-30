import SwiftUI

/// What ⌘K opens: the threads one was in last, and while one types, threads, projects and
/// what the app can do. It has something to show before anyone is asked.
@MainActor
@Observable
final class Palette {
    struct Row: Identifiable, Equatable {
        enum Aim: Equatable {
            case thread(ThreadReference)
            case project(String)
            case command(String)
            /// Looks for the words everywhere.
            case search(String)
            /// Has an agent look for them.
            case ask(String)
        }

        enum Sign: Equatable {
            /// Its picture and colour may come only later, so the row asks for them as it's drawn.
            case thread(id: String, name: String)
            case project(id: String, name: String)
            case symbol(String)
        }

        let aim: Aim
        let sign: Sign
        let title: MarkedText
        /// Whether there's something new in the thread.
        var isNew = false
        /// The project a thread belongs to.
        var place: String?
        /// At the end: how old it is, or its keys.
        var note: String?
        /// In place of a note, that it's done with.
        var ending: Ending?

        var id: String {
            switch aim {
            case .thread(let thread): "thread \(thread.threadID)"
            case .project(let id): "project \(id)"
            case .command(let id): "command \(id)"
            case .search: "search"
            case .ask: "ask"
            }
        }
    }

    /// Looks for words and gives so many rows at the most.
    typealias Find = @MainActor (_ words: String, _ most: Int) async -> [Row]

    private(set) var rows: [Row] = []
    private(set) var choice: Row.ID?
    private(set) var text = ""
    /// How many rows there's room for.
    private(set) var room: Int
    static let most = 8

    private let recents: [Row]
    /// The one to begin with: it's where one was before.
    private let first: Int
    private let find: Find
    @ObservationIgnored private var search: Task<Void, Never>?
    @ObservationIgnored private var pointer: CGPoint?

    /// - Parameter first: the one of the recent threads that's chosen as it opens.
    init(recents: [Row], first: Int, room: Int = most, find: @escaping Find) {
        self.recents = recents
        self.first = first
        self.room = room
        self.find = find
        showRecents()
    }

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var chosen: Row? { rows.first { $0.id == choice } }

    // MARK: - Typing

    func type(_ text: String) {
        guard text != self.text else { return }
        let before = words
        self.text = text
        guard words != before else { return }
        lookUp(keepsChoice: false)
    }

    /// There's more to find than before, such as the archived threads.
    func lookAgain() { if !words.isEmpty { lookUp(keepsChoice: true) } }

    func makeRoom(for count: Int) {
        guard count != room else { return }
        room = count
        if words.isEmpty { showRecents() } else { lookUp(keepsChoice: true) }
    }

    private func lookUp(keepsChoice: Bool) {
        search?.cancel()
        let words = words
        guard !words.isEmpty else {
            search = nil
            return showRecents()
        }
        // As in Search, one letter is too little for an agent.
        let last = [Self.everywhere(words)] + (words.count > 1 ? [Self.byAgent(words)] : [])
        let most = room - last.count
        search = Task {
            let found = await find(words, most)
            guard !Task.isCancelled else { return }
            let old = keepsChoice ? choice : nil
            rows = Array(found.prefix(most)) + last
            choice = rows.first { $0.id == old }?.id ?? rows[0].id
        }
    }

    private func showRecents() {
        rows = Array(recents.prefix(room))
        choice = rows.indices.contains(first) ? rows[first].id : rows.first?.id
    }

    static func everywhere(_ words: String) -> Row {
        Row(
            aim: .search(words), sign: .symbol("magnifyingglass"),
            title: MarkedText("Search for “\(words)”", ranges: []))
    }

    static func byAgent(_ words: String) -> Row {
        Row(
            aim: .ask(words), sign: .symbol(AgentSearch.symbol),
            title: MarkedText("Ask an agent to find “\(words)”", ranges: []))
    }

    // MARK: - Choosing

    /// Around the end, too, as in the system's own.
    func move(by steps: Int) {
        guard !rows.isEmpty else { return }
        let index = rows.firstIndex { $0.id == choice } ?? 0
        choice = rows[(index + steps + rows.count) % rows.count].id
    }

    /// The pointer chooses once it's moved, not where it happens to lie.
    func point(at row: Row.ID, _ place: CGPoint) {
        defer { pointer = place }
        guard let pointer, hypot(place.x - pointer.x, place.y - pointer.y) > 1 else { return }
        choice = row
    }

    /// What's chosen, once what was typed last is looked up. Fast fingers press Return
    /// before it is.
    func settled() async -> Row? {
        while let search {
            await search.value
            if search == self.search { break }
        }
        return chosen
    }
}
