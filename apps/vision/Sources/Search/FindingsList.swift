import SwiftUI

/// What a search found, in a section for each kind. A section that's still
/// looking or that failed says so and leaves the others alone.
struct FindingsList: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.openURL) private var openURL
    @Environment(\.openWindow) private var openWindow
    let top: Narrowing
    let shell: WebShell
    let searcher: Searcher
    let query: Searcher.Query
    let suggestions: [Suggestion]
    let onChoose: (Suggestion) -> Void
    let onOpen: () -> Void
    /// Searches everywhere again.
    let onWiden: () -> Void
    let onRefresh: () async -> Void
    @State private var prompt: ThreadPrompt?
    /// The sections that show all they have.
    @State private var whole: Set<FindingKind> = []
    @State private var opened: (finding: Finding.ID, thread: String)?

    /// How many a section begins with.
    private static let few = 3

    var body: some View {
        List(selection: selection) {
            top
            SuggestionSections(suggestions: suggestions, onChoose: onChoose)
            ForEach(FindingKind.allCases) { kind in
                if let part = searcher.parts[kind] { section(kind, part) }
            }
            if query.text.count > 1 {
                AgentSearchRow(search: shell.agentSearch, query: query, onAsk: ask)
            }
            if searcher.foundNothing { nothing.modifier(ListRemark()) }
        }
        .listStyle(.sidebar)
        .accessibilityIdentifier("findings")
        #if os(visionOS)
            .scrollInputBehavior(.enabled, for: .look)
        #else
            .scrollDismissesKeyboard(.immediately)
        #endif
        .refreshedByPulling { await onRefresh() }
        .environment(\.threadHand, hand)
        .environment(\.threadLinks, links)
        .environment(\.threadsPlace, .list(.search))
        .modifier(ThreadActionPrompts(prompt: $prompt, onRemoval: leave))
        .onChange(of: query) { whole = [] }
    }

    private var nothing: some View {
        ContentUnavailableView {
            Label("No results", systemImage: "magnifyingglass")
        } actions: {
            if query.isNarrow { Button("Search everywhere", action: onWiden) }
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private func section(_ kind: FindingKind, _ part: Searcher.Part) -> some View {
        let found = part.found
        let items = found?.items ?? []
        let isWhole = whole.contains(kind)
        // Whether there are any projects is known at once.
        let isHidden = kind == .projects && items.isEmpty
        if !isHidden, part.isLooking || !items.isEmpty || found == nil || found?.remark != nil {
            Section {
                switch part {
                case .failed(let reason):
                    Remark(text: reason, isAsking: false, onAgain: again)
                case .looking(nil):
                    placeholders
                case .looking, .found:
                    ForEach(isWhole ? items : Array(items.prefix(Self.few))) { item in
                        FindingRow(finding: item, shell: shell).tag(item.id)
                    }
                    if let remark = found?.remark {
                        Remark(text: remark, isAsking: part.isLooking, onAgain: again)
                    }
                }
            } header: {
                SearchHeading(title: kind.title, count: items.isEmpty ? nil : found?.count) {
                    if part.isLooking {
                        PatientProgress().controlSize(.small)
                            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                            .accessibilityLabel("Searching \(kind.title)")
                    }
                    if items.count > Self.few {
                        AllButton(kind: kind, count: found?.count ?? "", isWhole: isWhole) {
                            withAnimation(.unlessStill()) { whole.formSymmetricDifference([kind]) }
                        }
                    }
                }
            } footer: {
                if kind == .files, let places = found?.places, !items.isEmpty {
                    Text("In \(places.formatted(.list(type: .and)))")
                }
            }
        }
    }

    /// What was too slow the first time may have its answer by now.
    private func again() { Task { await onRefresh() } }

    /// Takes the room of the first few, so that what's below stays there.
    private var placeholders: some View {
        ForEach(0..<Self.few, id: \.self) { _ in
            VStack(alignment: .leading, spacing: 3) {
                Text("A thread that was found")
                Text("Its project").font(.subheadline)
            }
            .redacted(reason: .placeholder)
        }
        .accessibilityHidden(true)
        .selectionDisabled()
    }

    private func ask() {
        onOpen()
        Task { await shell.ask(for: query, in: places) }
    }

    // MARK: - Opening

    private var selection: Binding<Finding.ID?> {
        Binding {
            // Another list may have opened another thread since.
            let isThere = places.path(in: .search).first?.threadID == opened?.thread
            return places.isStacked || !isThere ? nil : opened?.finding
        } set: { id in
            guard let id,
                let finding = searcher.parts.values.lazy.compactMap({ part in
                    part.found?.items.first { $0.id == id }
                }).first
            else { return }
            open(finding)
        }
    }

    private func open(_ finding: Finding) {
        onOpen()
        switch finding {
        case .project(let id, _, _):
            places.enter(project: id, with: shell) { open($0.id, of: $0.projectID, as: finding) }
        case .thread(let thread, _): open(thread.id, of: thread.projectID, as: finding)
        case .message(let thread, let hit):
            open(thread.id, of: thread.projectID, as: finding, at: hit.seq)
        case .work(let item, _):
            if let id = item.threadId, let thread = model.board.thread(id) {
                open(id, of: thread.projectID, as: finding)
            } else {
                openURL(item.url)
            }
        case .file(let hit):
            guard let thread = open(hit.place.threadID, of: hit.place.projectID, as: finding) else { return }
            shell.side.open(.path(hit.path), in: thread)
            // The sidebar itself only can once a thread was on show.
            places.showsDetails = true
        }
    }

    @discardableResult
    private func open(
        _ id: String, of projectID: String, as finding: Finding, at message: Int? = nil
    ) -> ThreadReference? {
        guard let profileID = model.activeProfileID else { return nil }
        let thread = ThreadReference(profileID: profileID, threadID: id, projectID: projectID)
        opened = (finding.id, id)
        if let message { shell.conversation.find(message, in: id) }
        places.open(thread)
        return thread
    }

    private func leave(_ threads: [ThreadSummary], for _: String?) {
        if threads.contains(where: { $0.id == places.threads[.search]?.threadID }) { places.leave() }
        Task { await onRefresh() }
    }

    // MARK: - What their menus do

    private var hand: ThreadHand {
        ThreadHand(board: model.board, prompt: $prompt, onRemoval: leave)
    }

    private var links: ThreadLinks {
        ThreadLinks(
            open: { thread in reference(to: thread).map { places.open($0) } },
            openInWindow: { thread in
                if let reference = reference(to: thread) {
                    openWindow(id: WindowID.thread, value: reference)
                }
            },
            link: { thread in
                guard let server = model.activeProfile?.serverURL,
                    let path = reference(to: thread)?.path
                else { return nil }
                return ServerAddress.pageURL(server: server, path: path)
            })
    }

    private func reference(to thread: ThreadSummary) -> ThreadReference? {
        model.activeProfileID.map {
            ThreadReference(profileID: $0, threadID: thread.id, projectID: thread.projectID)
        }
    }
}

/// Why something may be missing, and the way to get it.
private struct Remark: View {
    let text: String
    let isAsking: Bool
    let onAgain: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The style of a list's labels would only dim the picture.
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
                Text(text)
            }
            .foregroundStyle(Shade.softWords)
            Button("Search again", action: onAgain)
                #if os(iOS)
                    .buttonStyle(.borderless)
                    .frame(minHeight: Reach.hand)
                #else
                    .frame(minHeight: 60)
                #endif
                .disabled(isAsking)
        }
        .font(.subheadline)
        .selectionDisabled()
    }
}

private struct AllButton: View {
    let kind: FindingKind
    let count: String
    let isWhole: Bool
    let action: () -> Void

    var body: some View {
        Button(isWhole ? "Fewer" : "All", action: action)
            .font(.subheadline)
            #if os(iOS)
                .buttonStyle(.borderless)
                .frame(minWidth: Reach.hand, minHeight: Reach.hand, alignment: .trailing)
            #else
                .frame(minHeight: 60)
            #endif
            .contentShape(.rect)
            // Taller than the heading, which keeps its distance to the rows.
            .padding(.vertical, -10)
            .accessibilityLabel(
                isWhole ? "Fewer \(kind.title)" : "All \(count) \(kind.title)")
    }
}

extension Finding {
    var thread: ThreadSummary? {
        switch self {
        case .thread(let thread, _), .message(let thread, _): thread
        case .project, .work, .file: nil
        }
    }

    /// Of a project that has one.
    var coordinatorID: String? { if case .project(_, _, let id) = self { id } else { nil } }
}
