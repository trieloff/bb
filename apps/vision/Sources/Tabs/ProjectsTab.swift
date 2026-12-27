import SwiftUI

/// All projects: first the coordinators the Decisions plugin knows, with their
/// threads, then those without one.
struct ProjectsTab: View {
    let shell: WebShell

    var body: some View {
        TabFrame(shell: shell, tab: .projects) { _ in ProjectList(shell: shell) }
    }
}

private struct ProjectList: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    @AppStorage("coordinatorOrder") private var order = CoordinatorOrder.hardest
    /// Unread ones keep their place until the person leaves the list.
    @State private var opened: Set<String> = []
    /// Beside the list, where an iPhone Duo has its buttons and the time.
    @State private var sides = Sides()
    @State private var pinDrag = PinDrag()

    var body: some View {
        let board = model.board
        let decisions = board.decisions ?? Decisions()
        let attention = board.desk.attention
        let lists = ThreadLists(
            threads: board.threads, decisions: board.decisions, attention: attention, at: board.time)
        let pinned = lists.pinnedCoordinators
        let coordinators = order.sort(
            lists.coordinators.filter { !$0.thread.isPinned }, decisions, attention, opened: opened,
            at: board.time)
        let others = ProjectListItem.items(
            board.projects, coordinators: decisions.coordinators, by: order)
        let paces = board.paces
        let byID = Dictionary(paces.map { ($0.id, $0) }) { first, _ in first }
        ThreadList(tab: .projects, families: coordinators, cards: pinned) {
            if !pinned.isEmpty {
                Section {
                } header: {
                    PinGrid(
                        families: pinned, all: lists.coordinators, paces: byID,
                        opened: places.isStacked ? nil : places.path(in: .projects).first?.threadID,
                        drag: pinDrag
                    )
                    .padding(.top, 12)
                    #if targetEnvironment(macCatalyst)
                        // Where the system would have the arrow that folds a section.
                        .padding(.trailing, -8)
                    #endif
                    .textCase(nil)
                    .listRowInsets(EdgeInsets())
                }
                .listSectionMargins(.top, 0)
            }
            let flock = pinned.isEmpty ? paces : lines(paces, without: pinned)
            if !coordinators.isEmpty, pinned.isEmpty || flock.contains(where: \.hasLine) {
                Section {
                    FlockRow(
                        paces: flock,
                        isQuiet: !pinned.isEmpty, working: lists.coordinators.count(where: \.isWorking),
                        questions: questions(attention, of: decisions), sides: sides)
                }
                // The lines go from one edge to the other.
                .listSectionMargins([.top, .horizontal], 0)
            }
            if !coordinators.isEmpty {
                Section {
                    ThreadRows(
                        families: coordinators, style: .working, places: lists.places, paces: byID)
                } header: {
                    OrderMenu(order: $order)
                }
            }
            if !others.isEmpty {
                Section {
                    ForEach(others) { item in
                        ProjectButton(
                            item: item, open: open, begin: { places.begin(in: item.id, with: shell) },
                            search: { places.search(.project(id: item.id, name: item.project.name)) })
                    }
                } header: {
                    if !lists.coordinators.isEmpty {
                        ListHeading(title: "Other projects", count: others.count)
                    }
                }
            }
        }
        .environment(\.pinDrag, pinned.isEmpty ? nil : pinDrag)
        #if targetEnvironment(macCatalyst)
            .listStyle(.sidebar)
        #else
            .listStyle(.insetGrouped)
        #endif
        .onGeometryChange(for: Sides.self) {
            Sides(leading: $0.safeAreaInsets.leading, trailing: $0.safeAreaInsets.trailing)
        } action: { sides = $0 }
        .onChange(of: places.threads[.projects]?.threadID, initial: true) { _, id in
            guard let id, let thread = board.threads.first(where: { $0.id == id }) else { return }
            if decisions.hasNews(thread, at: board.time) { opened.insert(id) }
        }
        .onChange(of: places.tab) { _, tab in
            if tab != .projects, places.threads[.projects] == nil { opened = [] }
        }
        .overlay {
            if lists.coordinators.isEmpty, others.isEmpty {
                ListStatus {
                    ContentUnavailableView("No projects", systemImage: AppTab.projects.symbol)
                }
            }
        }
    }

    /// Those that are cards have their lines there.
    private func lines(_ paces: [Pace], without pinned: [ThreadFamily]) -> [Pace] {
        let ids = Set(pinned.map(\.id))
        return paces.filter { !ids.contains($0.id) }
    }

    private func open(_ thread: ThreadSummary) {
        guard let server = model.activeProfileID else { return }
        places.open(
            ThreadReference(profileID: server, threadID: thread.id, projectID: thread.projectID))
    }

    private func questions(_ attention: Attention?, of decisions: Decisions) -> Int {
        (attention?.entries ?? []).count { entry in
            entry.kind == .question
                && [entry.threadID, entry.coordinator?.threadID].contains { id in
                    id.map { decisions.coordinators[$0] != nil } ?? false
                }
        }
    }
}

/// Leads to the coordinator that looks after a project, or to a first thread of it.
private struct ProjectButton: View {
    let item: ProjectListItem
    let open: (ThreadSummary) -> Void
    let begin: () -> Void
    let search: () -> Void

    var body: some View {
        Button {
            if let coordinator = item.coordinator { open(coordinator) } else { begin() }
        } label: {
            ProjectRow(item: item)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("New thread", systemImage: "square.and.pencil", action: begin)
            Button("Show threads", systemImage: "bubble.left.and.bubble.right", action: search)
        }
        .selectionDisabled()
    }
}

extension AppPlaces {
    /// To a new thread for that project.
    func begin(in project: String, with shell: WebShell) {
        shell.projectToBegin = project
        page = "/"
    }
}

/// What a list keeps clear of at its sides.
private struct Sides: Equatable, Sendable {
    var leading = 0.0
    var trailing = 0.0
}

/// All coordinators' lines together, with how many there are.
private struct FlockRow: View {
    @Environment(AppPlaces.self) private var places
    let paces: [Pace]
    /// Below cards it's only the lines.
    let isQuiet: Bool
    /// Also those that wait for the person while others go on.
    let working: Int
    let questions: Int
    let sides: Sides
    @ScaledMetric(relativeTo: .body) private var height = 92.0
    @ScaledMetric(relativeTo: .body) private var quietHeight = 56.0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !isQuiet {
                HStack(spacing: 8) {
                    let total = Text(paces.count == 1 ? "1 coordinator" : "\(paces.count) coordinators")
                        .bold().foregroundStyle(Shade.words)
                    Text("\(total), \(working) at work").foregroundStyle(Shade.softWords)
                    Spacer(minLength: 0)
                    if questions > 0 { questionButton }
                }
                .padding(.horizontal, 20)
                .frame(minHeight: RowSize.least)
            }
            if paces.contains(where: \.hasLine) {
                Flock(paces: paces)
                    .frame(height: isQuiet ? quietHeight : height)
                    .padding(.leading, -sides.leading)
                    .padding(.trailing, -sides.trailing)
                    .accessibilityHidden(true)
            }
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .selectionDisabled()
    }

    private var questionButton: some View {
        Button { places.choose(.inbox) } label: {
            HStack(spacing: 4) {
                Image(systemName: Attention.Entry.Kind.question.symbol)
                Text(questions, format: .number).monospacedDigit()
            }
            .bold()
            .foregroundStyle(Shade.asking)
            .frame(minWidth: RowSize.least, minHeight: RowSize.least, alignment: .trailing)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(questions == 1 ? "1 open question" : "\(questions) open questions")
        .accessibilityHint("Shows the Inbox")
    }
}

/// The heading over the coordinators says how they're sorted, and changes it.
private struct OrderMenu: View {
    @Binding var order: CoordinatorOrder

    var body: some View {
        Menu {
            Picker("Sort", selection: $order) {
                ForEach(CoordinatorOrder.allCases) { Text($0.title).tag($0) }
            }
        } label: {
            HStack(spacing: 5) {
                Text(order.title).font(.title3.bold())
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .foregroundStyle(Shade.words)
            .frame(minHeight: RowSize.least)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .textCase(nil)
        .padding(.vertical, -10)
        .accessibilityIdentifier("order")
    }
}
