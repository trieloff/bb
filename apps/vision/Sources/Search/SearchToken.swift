import SwiftUI

/// What narrows a search down, as a token in its field.
enum SearchToken: Hashable, Identifiable, Sendable {
    case project(id: String, name: String)
    /// A coordinator with the threads it started.
    case coordinator(id: String, name: String)
    case week
    case unread
    /// All that's about something, whatever it's called.
    case topic(id: String, name: String, threadIDs: Set<String>)

    var id: Self { self }

    var title: String {
        switch self {
        case .project(_, let name): "In \(name)"
        case .coordinator(_, let name): "From \(name)"
        case .week: "This week"
        case .unread: Word.unread
        case .topic(_, let name, _): name
        }
    }

    var symbol: String {
        switch self {
        case .project: "folder"
        case .coordinator: Coordinator.symbol
        case .week: "calendar"
        case .unread: "envelope.badge"
        case .topic: "chart.line.uptrend.xyaxis"
        }
    }

    static let topicKind = 4

    /// Only one of each kind makes sense.
    var kind: Int {
        switch self {
        case .project: 0
        case .coordinator: 1
        case .week: 2
        case .unread: 3
        case .topic: Self.topicKind
        }
    }
}

/// Which threads the tokens leave.
struct ThreadSieve: Equatable, Sendable {
    let tokens: [SearchToken]
    /// The threads that started others, by the ones they started.
    let parents: [String: String]
    let weekStart: Date

    init(
        _ tokens: [SearchToken], among threads: [ThreadSummary], at time: Date,
        calendar: Calendar = .current
    ) {
        self.tokens = tokens
        parents = Dictionary(
            threads.compactMap { thread in thread.familyID.map { (thread.id, $0) } }
        ) { first, _ in first }
        weekStart = calendar.dateInterval(of: .weekOfYear, for: time)?.start ?? time
    }

    var projectID: String? {
        tokens.lazy.compactMap { if case .project(let id, _) = $0 { id } else { nil } }.first
    }

    var coordinatorID: String? {
        tokens.lazy.compactMap { if case .coordinator(let id, _) = $0 { id } else { nil } }.first
    }

    /// The threads of a topic; nil without one.
    var threadIDs: Set<String>? {
        tokens.lazy.compactMap { if case .topic(_, _, let ids) = $0 { ids } else { nil } }.first
    }

    func leaves(_ thread: ThreadSummary) -> Bool {
        tokens.allSatisfy { token in
            switch token {
            case .project(let id, _): thread.projectID == id
            case .coordinator(let id, _): isFamily(thread, of: id)
            case .week: (thread.archivedAt ?? thread.attentionAt) >= weekStart
            case .unread: thread.isUnread && thread.archivedAt == nil
            case .topic(_, _, let ids): ids.contains(thread.id)
            }
        }
    }

    private func isFamily(_ thread: ThreadSummary, of coordinator: String) -> Bool {
        if thread.id == coordinator { return true }
        var visited: Set<String> = [thread.id]
        var next = parents[thread.id] ?? thread.familyID
        while let id = next, visited.insert(id).inserted {
            if id == coordinator { return true }
            next = parents[id]
        }
        return false
    }
}

extension SearchToken {
    /// What the search can be narrowed down to: what's typed as a name, or else
    /// where most of the threads found belong.
    static func offers(
        for text: String, besides tokens: [SearchToken], found: [ThreadSummary],
        projects: [ProjectSummary], coordinators: [ThreadSummary], at time: Date
    ) -> [SearchToken] {
        let taken = Set(tokens.map(\.kind))
        func named(_ name: String) -> Bool {
            text.count > 1 && name.localizedStandardContains(text)
        }
        func most(_ ids: [String]) -> String? {
            let counts = Dictionary(grouping: ids) { $0 }.mapValues(\.count)
            return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        }
        var offers: [SearchToken] = []
        let projectID = most(found.map(\.projectID))
        if let project = projects.first(where: { named($0.name) })
            ?? projects.first(where: { $0.id == projectID })
        {
            offers.append(.project(id: project.id, name: project.name))
        }
        let known = Set(coordinators.map(\.id))
        let coordinatorID = most(
            found.compactMap { thread in
                known.contains(thread.id) ? thread.id : thread.familyID.flatMap { known.contains($0) ? $0 : nil }
            })
        if let coordinator = coordinators.first(where: { named($0.title) })
            ?? coordinators.first(where: { $0.id == coordinatorID })
        {
            offers.append(.coordinator(id: coordinator.id, name: coordinator.title))
        }
        for token in [SearchToken.week, .unread] {
            let sieve = ThreadSieve([token], among: [], at: time)
            if found.contains(where: sieve.leaves) { offers.append(token) }
        }
        return offers.filter { !taken.contains($0.kind) }
    }
}

/// A token's words, with the picture of a project or a coordinator in front.
struct SearchTokenLabel: View {
    let token: SearchToken

    var body: some View {
        Label {
            Text(token.title)
        } icon: {
            if case .project(let id, let name) = token {
                ProjectDisc(id: id, name: name, side: 20)
            } else if case .coordinator(let id, let name) = token {
                ThreadTile(id: id, name: name, side: 20)
            } else {
                Image(systemName: token.symbol)
            }
        }
    }
}
