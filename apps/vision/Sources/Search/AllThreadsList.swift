import SwiftUI

/// Every thread there is, by day. The ones put away are read as the person
/// scrolls down to them.
struct AllThreadsList: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let top: Narrowing
    let archive: ThreadArchive
    let tokens: [SearchToken]

    var body: some View {
        let days = days
        let counted = count(of: days)
        let rowPlaces = rowPlaces
        ThreadList(tab: .search, families: days.families, onRefresh: restart, onLeave: forget) {
            top
            ForEach(days.days) { day in
                Section {
                    ThreadRows(families: day.families, places: rowPlaces, haveDiscs: true)
                } header: {
                    let count = day.id == days.days.first?.id ? counted : nil
                    SearchHeading(
                        title: day.title, count: count?.formatted(), spoken: count.map(words(for:)))
                }
            }
            if hasArchive, hasMore || archive.failure != nil { rest }
            if days.days.isEmpty, !hasArchive || !hasMore { nothing.modifier(ListRemark()) }
        }
        .listStyle(.sidebar)
        .task(id: filter) { await restart() }
    }

    // MARK: - What's listed

    private var settled: [ThreadSummary] {
        (model.board.decisions?.settled ?? []) + (hasArchive ? archive.threads : [])
    }

    private var rowPlaces: ThreadLists.Places {
        let board = model.board
        return ThreadLists.Places(
            threads: board.threads + settled, coordinators: board.decisions?.coordinators ?? [:],
            entries: (board.desk.attention?.entries ?? []).sorted(by: Attention.Entry.comesBefore))
    }

    private var days: ThreadDays {
        let board = model.board
        let settled = settled
        return ThreadDays(
            open: board.threads, archived: places.scope == .open ? [] : settled,
            horizon: hasArchive ? archive.horizon(for: filter) : nil, decisions: board.decisions,
            scope: places.scope,
            sieve: ThreadSieve(tokens, among: board.threads + settled, at: board.time),
            at: board.time)
    }

    /// Nothing put away for good is open, snoozed or unread.
    private var hasArchive: Bool {
        places.scope != .open && places.scope != .snoozed && !tokens.contains(.unread)
    }

    private var filter: ThreadArchive.Filter {
        let sieve = ThreadSieve(tokens, among: [], at: model.board.time)
        return .init(
            projectID: sieve.projectID, parentID: sieve.coordinatorID, threadIDs: sieve.threadIDs)
    }

    private var hasMore: Bool { archive.hasMore(for: filter) }

    private var names: [String: String] {
        Dictionary(model.board.projects.map { ($0.id, $0.name) }) { first, _ in first }
    }

    private func restart() async {
        guard let send = model.board.sending else { return }
        // Projects have names once the list is there.
        let isReady = filter.threadIDs != nil && model.board.hasLoaded
        if !isReady { await model.board.refresh() }
        await archive.restart(filter, names: names, send: send)
        // A topic is shown all at once, and doesn't wait for more than its own threads.
        if isReady { await model.board.refresh() }
    }

    /// All there are, as the server counts them, or as many as are listed.
    private func count(of days: ThreadDays) -> Int? {
        func threads(_ families: [ThreadFamily]) -> Int {
            families.reduce(0) { $0 + 1 + threads($1.members) }
        }
        return if places.scope == .all, tokens.isEmpty {
            archive.total
        } else if hasArchive, hasMore {
            nil
        } else {
            threads(days.families)
        }
    }

    /// What the number is of, for VoiceOver.
    private func words(for count: Int) -> String {
        places.scope == .snoozed
            ? "\(count.formatted()) snoozed" : "\(count.formatted()) thread\(count == 1 ? "" : "s")"
    }

    /// Reads on once it comes into view.
    private var rest: some View {
        Section {
            if let failure = archive.failure {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Couldn’t load older threads. \(failure)", systemImage: "wifi.exclamationmark")
                        .foregroundStyle(.secondary)
                    Button("Try again") { Task { await more() } }
                }
            } else if !isBeforeWeek {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .accessibilityElement()
                .accessibilityLabel("Loading older threads")
                .task(id: archive.pages) { await more() }
            }
        }
    }

    /// Whether everything still to come is older than the person wants it.
    private var isBeforeWeek: Bool {
        guard tokens.contains(.week), let horizon = archive.horizon else { return false }
        return horizon < ThreadSieve([.week], among: [], at: model.board.time).weekStart
    }

    private func more() async {
        // The first page is on its way already.
        guard archive.pages > 0 || archive.failure != nil, let send = model.board.sending else { return }
        await archive.more(names: names, send: send)
    }

    @ViewBuilder
    private var nothing: some View {
        if model.board.hasLoaded {
            ContentUnavailableView("No threads", systemImage: "bubble.left.and.bubble.right")
        } else if let failure = model.board.failure {
            ContentUnavailableView(
                "Couldn’t load threads", systemImage: "wifi.exclamationmark",
                description: Text(failure))
        } else {
            ProgressView()
        }
    }

    /// They may be in the archive now, further down.
    private func forget(_ threads: [ThreadSummary]) {
        for thread in threads { archive.forget(thread.id) }
        Task { await restart() }
    }
}

/// Why there's nothing in a list, below what narrows it down.
struct ListRemark: ViewModifier {
    func body(content: Content) -> some View {
        Section {
            content.frame(maxWidth: .infinity, minHeight: 320)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .selectionDisabled()
        }
    }
}

/// A heading of a list with what there is to say about how much is below.
struct SearchHeading<Extra: View>: View {
    let title: String
    let count: String?
    /// The count for VoiceOver, where that says more.
    var spoken: String?
    @ViewBuilder let extra: Extra

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.title3.bold())
                    // A heading is secondary by itself, so a style would add to that.
                    .foregroundStyle(Color.primary)
                if let count {
                    Text(count).font(.subheadline).monospacedDigit().foregroundStyle(Color.secondary)
                        .accessibilityLabel(spoken ?? count)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            extra
        }
        .textCase(nil)
    }
}

extension SearchHeading where Extra == EmptyView {
    init(title: String, count: String?, spoken: String? = nil) {
        self.init(title: title, count: count, spoken: spoken) { EmptyView() }
    }
}
