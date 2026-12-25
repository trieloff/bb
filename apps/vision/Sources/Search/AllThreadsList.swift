import SwiftUI

/// Every thread there is, by day. The ones put away are read as the person
/// scrolls down to them.
struct AllThreadsList: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let archive: ThreadArchive
    let tokens: [SearchToken]
    @State private var prompt: ThreadPrompt?

    var body: some View {
        let days = days
        let counted = count(of: days)
        List(selection: selection) {
            ForEach(days.days) { day in
                Section {
                    rows(day.families)
                } header: {
                    SearchHeading(title: day.title, count: day.id == days.days.first?.id ? counted : nil)
                }
            }
            if hasArchive, archive.hasMore || archive.failure != nil { rest }
        }
        .listStyle(.sidebar)
        .accessibilityIdentifier("threads")
        #if os(visionOS)
            .scrollInputBehavior(.enabled, for: .look)
        #endif
        .task(id: filter) { await restart() }
        .refreshable {
            await model.board.refreshAll()
            await restart()
        }
        .overlay {
            if days.days.isEmpty, !hasArchive || !archive.hasMore { nothing.modifier(ListGround()) }
        }
        .modifier(ThreadActionPrompts(prompt: $prompt, onRemoval: leave))
    }

    // MARK: - What's listed

    private var days: ThreadDays {
        let board = model.board
        let settled = (board.decisions?.settled ?? []) + (hasArchive ? archive.threads : [])
        return ThreadDays(
            open: board.threads, archived: places.scope == .open ? [] : settled,
            horizon: hasArchive ? archive.horizon : nil, decisions: board.decisions,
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
        return .init(projectID: sieve.projectID, parentID: sieve.coordinatorID)
    }

    private var names: [String: String] {
        Dictionary(model.board.projects.map { ($0.id, $0.name) }) { first, _ in first }
    }

    private func restart() async {
        guard let send = model.board.sending else { return }
        // Projects have names once the list is there.
        await model.board.refresh()
        await archive.restart(filter, names: names, send: send)
    }

    /// All there are, as the server counts them, or as many as are listed.
    private func count(of days: ThreadDays) -> String? {
        func threads(_ families: [ThreadFamily]) -> Int {
            families.reduce(0) { $0 + 1 + threads($1.members) }
        }
        let count: Int? =
            if places.scope == .all, tokens.isEmpty {
                archive.total
            } else if hasArchive, archive.hasMore {
                nil
            } else {
                threads(days.families)
            }
        return count.map {
            switch places.scope {
            case .snoozed: "\($0.formatted()) snoozed"
            default: "\($0.formatted()) thread\($0 == 1 ? "" : "s")"
            }
        }
    }

    // MARK: - Rows

    private func rows(_ families: [ThreadFamily]) -> some View {
        let rows = ThreadListRow.rows(of: families) { model.board.openFamilies.contains($0.id) }
        return ForEach(rows) { row in
            let next = ThreadListRow.next(after: row, in: rows)
            ThreadRow(row: row, showsProject: true) {
                withAnimation { model.board.setFamily(row.id, isOpen: !row.isOpen) }
            }
            .tag(row.id)
            .modifier(
                ThreadRowActions(family: row.family, prompt: $prompt, next: next) {
                    leave(row.family.thread, for: $0)
                })
        }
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
            ContentUnavailableView("No threads", systemImage: "bubble.left.and.text.bubble.right")
        } else if let failure = model.board.failure {
            ContentUnavailableView(
                "Couldn’t load threads", systemImage: "wifi.exclamationmark",
                description: Text(failure))
        } else {
            ProgressView()
        }
    }

    // MARK: - Opening

    /// With the thread after the list, nothing is selected in it, so tapping the
    /// one left a moment ago goes back to it.
    private var selection: Binding<String?> {
        Binding {
            places.isStacked ? nil : places.threads[.search]?.threadID
        } set: { id in
            guard let id, let thread = thread(id), let profileID = model.activeProfileID else { return }
            places.open(
                ThreadReference(profileID: profileID, threadID: id, projectID: thread.projectID))
        }
    }

    private func thread(_ id: String) -> ThreadSummary? {
        model.board.thread(id) ?? archive.threads.first { $0.id == id }
    }

    private func leave(_ thread: ThreadSummary, for next: String?) {
        archive.forget(thread.id)
        // It may be in the archive now, further down.
        Task { await restart() }
        guard places.threads[.search]?.threadID == thread.id else { return }
        if let next, model.board.decisions != nil {
            selection.wrappedValue = next
        } else {
            places.leave()
        }
    }
}

/// The ground a list has, which an empty one on an iPhone goes without.
struct ListGround: ViewModifier {
    @Environment(AppPlaces.self) private var places

    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, maxHeight: .infinity)
            #if os(iOS)
                .background {
                    if places.isStacked { Color(.systemGroupedBackground).ignoresSafeArea() }
                }
            #endif
    }
}

/// What a thread's row offers when it's held or swiped.
struct ThreadRowActions: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let family: ThreadFamily
    @Binding var prompt: ThreadPrompt?
    var next: String?
    let onRemoval: (String?) -> Void

    private var reference: ThreadReference? {
        model.activeProfileID.map {
            ThreadReference(
                profileID: $0, threadID: family.id, projectID: family.thread.projectID)
        }
    }

    private var link: URL? {
        guard let server = model.activeProfile?.serverURL, let path = reference?.path else { return nil }
        return ServerAddress.pageURL(server: server, path: path)
    }

    /// Without the plugin, bb only has its archive.
    private var isInArchive: Bool {
        model.board.decisions == nil && family.thread.archivedAt != nil
    }

    func body(content: Content) -> some View {
        if isInArchive {
            content.contextMenu {
                Button("Unarchive", systemImage: "arrow.uturn.backward") {
                    Task { await model.board.perform(.unarchive, on: family.thread) }
                }
                if let link {
                    Button("Copy link", systemImage: "link") { UIPasteboard.general.url = link }
                    ShareLink(item: link)
                }
            }
        } else {
            content
                .contextMenu {
                    ThreadActionItems(
                        family: family, link: link,
                        openInWindow: {
                            if let reference { openWindow(id: WindowID.thread, value: reference) }
                        }, prompt: $prompt, next: next, onRemoval: onRemoval)
                }
                .modifier(
                    ThreadSwipeActions(
                        family: family, prompt: $prompt, next: next, onRemoval: onRemoval))
        }
    }
}

/// A heading of a list with what there is to say about how much is below.
struct SearchHeading<Extra: View>: View {
    let title: String
    let count: String?
    @ViewBuilder let extra: Extra

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    // A heading is secondary by itself, so a style would add to that.
                    .foregroundStyle(Color.primary)
                if let count {
                    Text(count).font(.subheadline).monospacedDigit().foregroundStyle(Color.secondary)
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
    init(title: String, count: String?) {
        self.init(title: title, count: count) { EmptyView() }
    }
}
