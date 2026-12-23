import Foundation

/// A thread with the ones it started, as far as they are in the same place.
struct ThreadFamily: Identifiable, Hashable, Sendable {
    let thread: ThreadSummary
    var members: [ThreadFamily] = []
    var shelf: ThreadShelf
    /// The most urgent of the family's, for while it's folded.
    var state: ThreadSummary.State
    var isUnread: Bool
    /// The first of the family's places among the pinned threads.
    var pinOrder: String?
    let arrivedAt: Date

    var id: String { thread.id }

    init(_ thread: ThreadSummary, on shelf: ThreadShelf = .now, since arrivedAt: Date? = nil) {
        self.thread = thread
        self.shelf = shelf
        self.arrivedAt = arrivedAt ?? thread.updatedAt
        state = thread.state
        isUnread = thread.isUnread
        pinOrder = thread.isPinned ? thread.pinOrder : nil
    }

    /// Whether nothing in it works or asks, and it can be put away.
    var isAtRest: Bool {
        thread.state != .needsYou && thread.state != .running && members.allSatisfy(\.isAtRest)
    }

    /// Whether it has something for the person, as a folded project counts.
    var needsAttention: Bool { state == .needsYou || state == .failed || isUnread }

    /// Puts the members in order and takes in what they add up to.
    private mutating func gather(isCoordinator: Bool) {
        members.sort { ($0.thread.createdAt, $0.id) < ($1.thread.createdAt, $1.id) }
        for member in members {
            switch member.state {
            case .needsYou, .running: state = min(state, member.state)
            // Workers report to their coordinator, and it reads them without
            // marking them read.
            case .failed, .unread: if !isCoordinator { state = min(state, .unread) }
            case .idle: break
            }
            if member.isUnread, !isCoordinator { isUnread = true }
        }
        pinOrder = pinOrder ?? members.compactMap(\.pinOrder).min()
        shelf = familyShelf
    }

    /// A family is one piece of work. Any of it still going on keeps all of it
    /// waiting, and only a question brings it back to the person.
    private var familyShelf: ThreadShelf {
        switch shelf {
        case .coordinators:
            // The section folds, and a question must not hide in it.
            state == .needsYou ? .nextAction : .coordinators
        case .nextAction, .waiting:
            if members.contains(where: { $0.shelf == .pinned }) {
                .pinned
            } else if members.contains(where: { $0.shelf == .nextAction && $0.state == .needsYou }) {
                .nextAction
            } else if shelf == .waiting || members.contains(where: { $0.shelf == .waiting }) {
                .waiting
            } else {
                .nextAction
            }
        default: shelf
        }
    }

    /// The threads as families. Threads are together only when they share a
    /// place: a snoozed child of a thread in use is a family of its own.
    static func families(
        of threads: [ThreadSummary], coordinators: Set<String>,
        on shelf: (ThreadSummary) -> ThreadShelf, since arrivedAt: (ThreadSummary) -> Date
    ) -> [ThreadFamily] {
        let shelves = Dictionary(threads.map { ($0.id, shelf($0)) }) { first, _ in first }
        var parents: [String: String] = [:]
        for thread in threads {
            // A coordinator is never tucked away under another thread.
            guard shelves[thread.id] != .coordinators, let parent = thread.familyID,
                parent != thread.id, let place = shelves[parent],
                place.parking == shelves[thread.id]?.parking
            else { continue }
            parents[thread.id] = parent
        }
        // Threads that would be each other's parents are nobody's child.
        for id in parents.keys.sorted() {
            var path: Set<String> = []
            var next: String? = id
            while let current = next {
                if !path.insert(current).inserted {
                    parents[current] = nil
                    break
                }
                next = parents[current]
            }
        }
        let children = Dictionary(grouping: threads) { parents[$0.id] }
        func family(_ thread: ThreadSummary) -> ThreadFamily {
            var family = ThreadFamily(
                thread, on: shelves[thread.id] ?? .nextAction, since: arrivedAt(thread))
            family.members = (children[thread.id] ?? []).map(family(_:))
            family.gather(isCoordinator: coordinators.contains(thread.id))
            return family
        }
        return (children[nil] ?? []).map(family(_:))
    }
}
