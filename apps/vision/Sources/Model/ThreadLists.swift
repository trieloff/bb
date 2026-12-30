import Foundation

/// What the tabs Work and Projects list, worked out once for all rows. In
/// Work, each thread is only in the first of its sections that it fits, and
/// coordinators are in none: they have a tab of their own.
struct ThreadLists: Equatable, Sendable {
    /// What a row has to know about the other threads.
    struct Places: Equatable, Sendable {
        /// The coordinator each thread works for, or its project where there's none.
        var names: [String: String] = [:]
        /// The first thing each waits for.
        var signs: [String: Attention.Entry.Kind] = [:]
    }

    /// The person's order.
    var pinned: [ThreadFamily] = []
    /// The latest answer first.
    var unread: [ThreadFamily] = []
    /// Began last first.
    var working: [ThreadFamily] = []
    var coordinators: [ThreadFamily] = []
    /// Those of them that the person has in front, in their order.
    var pinnedCoordinators: [ThreadFamily] = []
    var places = Places()

    /// `opened` are those the person has just read, which stay where they were.
    init(
        threads: [ThreadSummary], decisions: Decisions?, attention: Attention?,
        opened: Set<String> = [], at time: Date
    ) {
        let known = decisions ?? Decisions()
        let entries = (attention?.entries ?? []).sorted(by: Attention.Entry.comesBefore)
        places = Places(threads: threads, coordinators: known.coordinators, entries: entries)
        let families = ThreadFamily.families(
            of: threads, coordinators: Set(known.coordinators.keys),
            on: {
                known.coordinators[$0.id] != nil
                    ? .coordinators : ThreadShelves.shelf(of: $0, known, at: time)
            },
            since: \.attentionAt)
        // What a coordinator started is work of its own, and its row says for whom.
        func pieces(_ family: ThreadFamily) -> [ThreadFamily] {
            known.coordinators[family.id] == nil ? [family] : family.members.flatMap(pieces)
        }
        coordinators = families.filter { known.coordinators[$0.id] != nil }
        for family in families.flatMap(pieces) {
            let isAway =
                family.shelf.parking != nil || known.isSnoozed(family.thread, at: time)
            if !isAway { pinned += family.pinned }
            if !isAway, family.isUnread || family.contains(anyOf: opened) {
                unread.append(family)
            } else if family.isWorking {
                working.append(family)
            }
        }
        pinned.removeAll { known.coordinators[$0.id] != nil }
        let listed = Set(pinned.map(\.id))
        unread.removeAll { listed.contains($0.id) }
        working.removeAll { listed.contains($0.id) }
        let byPin = { (one: ThreadFamily, other: ThreadFamily) in
            (one.thread.pinOrder ?? "~", one.id) < (other.thread.pinOrder ?? "~", other.id)
        }
        pinned.sort(by: byPin)
        pinnedCoordinators = coordinators.filter(\.thread.isPinned).sorted(by: byPin)
        working.sort { ($0.worker.since, $1.id) > ($1.worker.since, $0.id) }
        let spoke = Dictionary(
            unread.map { ($0.id, $0.speaker(insteadOf: opened).attentionAt) }
        ) { first, _ in first }
        unread.sort { (spoke[$0.id] ?? .distantPast, $1.id) > (spoke[$1.id] ?? .distantPast, $0.id) }
    }
}

extension ThreadLists.Places {
    init(
        threads: [ThreadSummary], coordinators: [String: Coordinator], entries: [Attention.Entry]
    ) {
        let byID = Dictionary(threads.map { ($0.id, $0) }) { first, _ in first }
        let ofProjects = Dictionary(
            threads.filter { coordinators[$0.id] != nil }.map { ($0.projectID, $0) }
        ) { $0.id < $1.id ? $0 : $1 }
        for thread in threads {
            guard coordinators[thread.id] == nil else {
                names[thread.id] = thread.projectName
                continue
            }
            var owner: ThreadSummary?
            var seen: Set = [thread.id]
            var next = thread.familyID
            while owner == nil, let id = next, seen.insert(id).inserted, let above = byID[id] {
                if coordinators[id] != nil { owner = above }
                next = above.familyID
            }
            owner = owner ?? ofProjects[thread.projectID]
            names[thread.id] = owner?.title.withoutCoordinator ?? thread.projectName
        }
        for entry in entries {
            for id in [entry.threadID, entry.coordinator?.threadID].compactMap(\.self)
            where signs[id] == nil {
                signs[id] = entry.kind
            }
        }
    }
}

extension ThreadSummary {
    /// Since when it has been working, or resting.
    var since: Date { statusChangedAt ?? updatedAt }

    /// How long it has worked or waits for an answer, or when it last had news.
    func time(at now: Date) -> String {
        if let archivedAt { return archivedAt.when(from: now) }
        return switch state {
        case .running: since.howLong(until: now)
        case .needsYou: attentionAt.howLong(until: now)
        case .failed, .unread, .idle: attentionAt.when(from: now)
        }
    }
}

extension ThreadFamily {
    var isWorking: Bool { thread.state == .running || members.contains(where: \.isWorking) }

    /// How it goes, for one that has `sign`. An agent can work on while its card
    /// waits for the person, but not in the middle of a question.
    func status(with sign: Attention.Entry.Kind?) -> String? {
        if isWorking, thread.state != .needsYou { return Word.working }
        return sign?.spoken ?? (thread.state == .failed ? thread.state.label : nil)
    }

    /// The one to tell of while the family works.
    var worker: ThreadSummary {
        if thread.state == .running { return thread }
        return members.filter(\.isWorking).map(\.worker).max { $0.since < $1.since } ?? thread
    }

    /// The one whose answer is news.
    var speaker: ThreadSummary {
        if thread.isUnread { return thread }
        return members.filter(\.isUnread).map(\.speaker).max { $0.attentionAt < $1.attentionAt }
            ?? thread
    }

    /// Once all is read, one of those `opened` still speaks for it.
    func speaker(insteadOf opened: Set<String>) -> ThreadSummary {
        guard !isUnread, !opened.isEmpty else { return speaker }
        return everyone.filter { opened.contains($0.id) }.max { $0.attentionAt < $1.attentionAt }
            ?? speaker
    }

    func contains(_ id: String?) -> Bool {
        thread.id == id || members.contains { $0.contains(id) }
    }

    func contains(anyOf ids: Set<String>) -> Bool {
        !ids.isEmpty && (ids.contains(thread.id) || members.contains { $0.contains(anyOf: ids) })
    }

    /// The family of a thread in it.
    func family(of id: String) -> ThreadFamily? {
        if thread.id == id { return self }
        for member in members { if let found = member.family(of: id) { return found } }
        return nil
    }

    /// Those of its threads that are pinned, each with its own.
    fileprivate var pinned: [ThreadFamily] {
        (thread.isPinned ? [self] : []) + members.flatMap(\.pinned)
    }

    /// All its threads that are unread.
    var unreadThreads: [ThreadSummary] {
        (thread.isUnread ? [thread] : []) + members.flatMap(\.unreadThreads)
    }
}

/// How the coordinators are sorted.
enum CoordinatorOrder: String, CaseIterable, Identifiable, Sendable {
    case hardest, name, activity, pulls

    var id: Self { self }

    var title: String {
        switch self {
        case .hardest: "Hardest"
        case .name: "Name"
        case .activity: "Last active"
        case .pulls: "Most PRs"
        }
    }

    /// The hardest first has those at the end where nothing waits or works, and
    /// there's little to do or to read. Those `opened` were unread until now.
    func sort(
        _ families: [ThreadFamily], _ decisions: Decisions, _ attention: Attention?,
        opened: Set<String> = [], at time: Date
    ) -> [ThreadFamily] {
        func sorted<Key: Comparable>(_ key: (ThreadFamily) -> Key) -> [ThreadFamily] {
            families.map { (key($0), $0) }
                .sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1.id < $1.1.id }.map(\.1)
        }
        switch self {
        case .name:
            return families.sorted {
                $0.thread.title.withoutCoordinator
                    .localizedStandardCompare($1.thread.title.withoutCoordinator)
                    == .orderedAscending
            }
        case .activity: return sorted { -$0.lastActive.timeIntervalSince1970 }
        case .pulls: return sorted { -(decisions.coordinators[$0.id]?.metrics?.open ?? 0) }
        case .hardest:
            var places: [String: Double] = [:]
            let entries = (attention?.entries ?? []).sorted(by: Attention.Entry.comesBefore)
            for (place, entry) in entries.enumerated() {
                for id in [entry.threadID, entry.coordinator?.threadID].compactMap(\.self)
                where places[id] == nil {
                    places[id] = Double(place)
                }
            }
            // No difficulty comes near the first number.
            let all = sorted {
                places[$0.id].map { $0 - 1e6 } ?? -(decisions.coordinators[$0.id]?.difficulty ?? -1)
            }
            let isCalm = { (family: ThreadFamily) in
                guard places[family.id] == nil, !family.isWorking, !opened.contains(family.id),
                    !decisions.hasNews(family.thread, at: time),
                    let coordinator = decisions.coordinators[family.id]
                else { return false }
                return coordinator.isQuiet
                    || coordinator.openQuestions == 0
                        && decisions.isSnoozed(family.thread, at: time)
            }
            return all.filter { !isCalm($0) } + all.filter(isCalm)
        }
    }
}

extension ThreadFamily {
    fileprivate var lastActive: Date {
        members.reduce(thread.updatedAt) { max($0, $1.lastActive) }
    }
}
