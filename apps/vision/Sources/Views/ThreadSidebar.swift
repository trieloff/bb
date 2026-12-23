import SwiftUI

/// The active server's threads as a native list. A thread opens in a window of
/// its own from its row on Apple Vision Pro, and from its menu on iPad too.
struct ThreadSidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Binding var selection: String?
    /// On the flat half of a folded iPhone Duo, where a search field would
    /// only take room from the threads.
    var isDesk = false
    @State private var search = ""
    @State private var prompt: ThreadPrompt?
    @AppStorage("showsMoreCoordinators") private var showsMoreCoordinators = false
    @AppStorage("showsSnoozed") private var showsSnoozed = false

    #if os(visionOS)
        /// With the row's insets this makes 60 points, Apple's smallest
        /// comfortable target for eyes.
        static let rowHeight: CGFloat = 52
    #else
        static let rowHeight: CGFloat = 36
    #endif

    /// What the selection is while the inbox shows and not a thread.
    static let inbox = "inbox"

    var body: some View {
        let shelves = shelves
        List(selection: $selection) {
            if let inbox = model.board.inbox, search.isEmpty {
                Label("Decisions", systemImage: "checklist")
                    .badge(inbox.count)
                    .frame(minHeight: Self.rowHeight)
                    .tag(Self.inbox)
                    .accessibilityIdentifier("decisions")
            }
            if !shelves.now.isEmpty {
                Section("Now") { rows(shelves.now) }
            }
            if !shelves.pinned.isEmpty {
                Section("Pinned") { rows(shelves.pinned) }
            }
            if !shelves.coordinators.isEmpty {
                Section("Coordinators") { rows(shelves.coordinators) }
            }
            if !shelves.moreCoordinators.isEmpty {
                Section("More coordinators", isExpanded: isExpanded($showsMoreCoordinators)) {
                    rows(shelves.moreCoordinators)
                }
            }
            ForEach(shelves.projects) { project in
                Section(project.name) { rows(project.threads, showsProject: false) }
            }
            if !shelves.snoozed.isEmpty {
                Section("Snoozed", isExpanded: isExpanded($showsSnoozed)) {
                    rows(shelves.snoozed)
                }
            }
        }
        .listStyle(.sidebar)
        #if os(visionOS)
            .scrollInputBehavior(.enabled, for: .look)
        #endif
        .modifier(ThreadSearch(text: $search, isOffered: !isDesk))
        .refreshable { await model.board.refreshAll() }
        .overlay { placeholder(shelves) }
        .modifier(ThreadActionPrompts(prompt: $prompt, onRemoval: leave))
        .task { await model.board.watch() }
    }

    private func rows(_ threads: [ThreadSummary], showsProject: Bool = true) -> some View {
        ForEach(threads) { thread in
            ThreadRow(
                thread: thread, coordinator: model.board.decisions.coordinators[thread.id],
                wakesAt: model.board.decisions.snoozes[thread.id], showsProject: showsProject
            ) { openInWindow(thread) }
                .tag(thread.id)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 8))
                .contextMenu {
                    ThreadActionItems(
                        thread: thread, link: link(to: thread),
                        openInWindow: { openInWindow(thread) }, prompt: $prompt,
                        onRemoval: { leave(thread) })
                }
                .modifier(
                    ThreadSwipeActions(thread: thread, prompt: $prompt) { leave(thread) })
        }
    }

    private func openInWindow(_ thread: ThreadSummary) {
        guard let reference = reference(to: thread) else { return }
        openWindow(id: WindowID.thread, value: reference)
    }

    /// The page doesn't stay on a thread archived or deleted from the list.
    private func leave(_ thread: ThreadSummary) {
        if selection == thread.id { model.requestedPath = "/" }
    }

    private func reference(to thread: ThreadSummary) -> ThreadReference? {
        model.activeProfileID.map {
            ThreadReference(profileID: $0, threadID: thread.id, projectID: thread.projectID)
        }
    }

    private func link(to thread: ThreadSummary) -> URL? {
        guard let server = model.activeProfile?.serverURL, let path = reference(to: thread)?.path
        else { return nil }
        return ServerAddress.pageURL(server: server, path: path)
    }

    // MARK: - Grouping

    private func matches(_ thread: ThreadSummary) -> Bool {
        search.isEmpty || thread.title.localizedStandardContains(search)
            || thread.projectName.localizedStandardContains(search)
    }

    private var shelves: ThreadShelves {
        let projects = model.board.projects.map { project in
            ProjectSummary(
                id: project.id, name: project.name, threads: project.threads.filter(matches))
        }
        return ThreadShelves(projects: projects, decisions: model.board.decisions, at: .now)
    }

    /// A folded section still shows what a search finds in it.
    private func isExpanded(_ isShown: Binding<Bool>) -> Binding<Bool> {
        search.isEmpty ? isShown : .constant(true)
    }

    @ViewBuilder
    private func placeholder(_ shelves: ThreadShelves) -> some View {
        if model.board.projects.isEmpty {
            if let failure = model.board.failure {
                ContentUnavailableView(
                    "Couldn't load threads", systemImage: "wifi.exclamationmark",
                    description: Text(failure))
            } else if model.board.hasLoaded {
                ContentUnavailableView(
                    "No threads yet", systemImage: "bubble.left.and.text.bubble.right")
            } else {
                ProgressView()
            }
        } else if !search.isEmpty, shelves.isEmpty {
            ContentUnavailableView.search(text: search)
        }
    }
}

private struct ThreadSearch: ViewModifier {
    @Binding var text: String
    let isOffered: Bool

    func body(content: Content) -> some View {
        if isOffered {
            content.searchable(text: $text, prompt: "Search threads")
        } else {
            content
        }
    }
}

private struct ThreadRow: View {
    let thread: ThreadSummary
    let coordinator: Coordinator?
    let wakesAt: Date?
    let showsProject: Bool
    let openInWindow: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            StateBadge(state: thread.state)
            VStack(alignment: .leading, spacing: 2) {
                Text(thread.title).lineLimit(1)
                if let coordinator {
                    CoordinatorDetails(coordinator: coordinator)
                } else if showsProject {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            #if os(visionOS)
                Button(
                    "Open in its own window", systemImage: "macwindow.badge.plus",
                    action: openInWindow
                )
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .buttonBorderShape(.circle)
                .help("Open in its own window")
            #endif
        }
        .frame(minHeight: ThreadSidebar.rowHeight)
        .padding(.vertical, coordinator == nil ? 0 : 3)
    }

    private var caption: String {
        var state = thread.state == .idle ? nil : thread.state.label
        if let wakesAt, wakesAt > .now {
            state = "Wakes \(wakesAt.formatted(.relative(presentation: .named)))"
        }
        return [state, thread.projectName].compactMap { $0 }.joined(separator: " · ")
    }
}
