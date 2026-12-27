/// Where a thread goes among the pinned ones: right behind one and right before another of
/// all that are, as the server wants it, not only of those that are shown beside it.
struct PinOrder: Equatable, Sendable {
    let after: String?
    let before: String?
    /// All pinned ones, the moved one in its new place.
    let all: [String]

    /// - Parameters:
    ///   - shown: some of them in the order they should have, with the moved one.
    ///   - all: all of them as they are, or without the moved one if it's to be pinned.
    init(of id: String, in shown: [String], among all: [String]) {
        var all = all.filter { $0 != id }
        let known = Set(all)
        let parts = shown.split(separator: id, maxSplits: 1, omittingEmptySubsequences: false)
        let place: Int
        if let earlier = parts.first?.last(where: known.contains), let index = all.firstIndex(of: earlier) {
            place = index + 1
        } else if let later = parts.last?.first(where: known.contains),
            let index = all.firstIndex(of: later)
        {
            place = index
        } else {
            place = 0
        }
        after = place > 0 ? all[place - 1] : nil
        before = place < all.count ? all[place] : nil
        all.insert(id, at: place)
        self.all = all
    }
}

extension ThreadSummary {
    /// Whether it's pinned, and its key among those that are.
    struct Pin: Equatable, Sendable {
        let isPinned: Bool
        let order: String?
    }
}

extension [ProjectSummary] {
    var pins: [String: ThreadSummary.Pin] {
        reduce(into: [:]) { pins, project in
            for thread in project.threads {
                pins[thread.id] = ThreadSummary.Pin(isPinned: thread.isPinned, order: thread.pinOrder)
            }
        }
    }

    /// With other pins for those threads that are among them.
    func with(_ pins: [String: ThreadSummary.Pin]) -> [ProjectSummary] {
        var projects = self
        for project in projects.indices {
            for index in projects[project].threads.indices {
                guard let pin = pins[projects[project].threads[index].id] else { continue }
                projects[project].threads[index].isPinned = pin.isPinned
                projects[project].threads[index].pinOrder = pin.order
            }
        }
        return projects
    }
}
