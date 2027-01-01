import SwiftUI

/// All projects: first the coordinators the Decisions plugin knows, with their
/// threads, then the projects without one.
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
    @AppStorage("showsArchivedProjects") private var showsArchived = false
    /// Unread ones keep their place until the person leaves the list.
    @State private var read: Set<String> = []
    /// Beside the list, where an iPhone Duo has its buttons and the time.
    @State private var sides = Sides()
    @State private var pinDrag = PinDrag()
    @State private var pictures = WaterPictures()
    @State private var ruler = ListRuler()
    /// Without the room at the sides.
    @State private var width = 0.0
    /// When the water came while the list was on show already, which it would move.
    @State private var isHoldingBack = false
    @ScaledMetric(relativeTo: .body) private var unit = 1.0
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let board = model.board
        let decisions = board.decisions ?? Decisions()
        let attention = board.desk.attention
        let lists = ThreadLists(
            threads: board.threads, decisions: board.decisions, attention: attention, at: board.time)
        let pinned = lists.pinnedCoordinators
        // The list would crash on news that its rows' closure hears of before the rows do.
        let known = decisions.coordinators
        let groups = CoordinatorGroups(
            order.sort(
                lists.coordinators.filter { !$0.thread.isPinned }, decisions, attention, opened: read,
                at: board.time), known, signs: lists.places.signs)
        let coordinators = groups.all
        let entries = entries(attention, of: groups.forYou)
        let opened = { [places] in places.isStacked ? nil : places.path(in: .projects).first?.threadID }
        let others = OtherProjects(board.projects, decisions: decisions, by: order)
        let water = board.water.water
        ThreadList(tab: .projects, families: coordinators, cards: pinned, folds: false) {
            if !pinned.isEmpty {
                Section {
                } header: {
                    PinGrid(
                        families: pinned, all: lists.coordinators,
                        opened: opened, drag: pinDrag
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
            if !coordinators.isEmpty, pinned.isEmpty || water != nil {
                Section {
                    BandRow(
                        water: water, count: lists.coordinators.count,
                        working: lists.coordinators.count(where: \.isWorking),
                        questions: questions(attention, of: decisions), pictures: pictures,
                        above: pinned.count, hasBand: hasBand, measures: measures, ruler: ruler,
                        sides: sides)
                }
                // The water goes from one edge to the other.
                .listSectionMargins([.top, .horizontal], 0)
            }
            if !groups.forYou.isEmpty {
                Section {
                    CoordinatorRows(families: groups.forYou, coordinators: known, entries: entries)
                } header: {
                    ListHeading(title: Word.forYou, count: groups.forYou.count)
                }
            }
            if !groups.atWork.isEmpty {
                Section {
                    CoordinatorRows(families: groups.atWork, coordinators: known)
                } header: {
                    ListHeading(title: Word.atWork, count: groups.atWork.count)
                }
            }
            if !groups.waiting.isEmpty {
                Section {
                    CoordinatorChips(families: groups.waiting, coordinators: known, opened: opened)
                } header: {
                    ListHeading(title: "Waiting", count: groups.waiting.count)
                }
            }
            if !groups.quiet.isEmpty {
                Section {
                    CoordinatorChips(
                        families: groups.quiet, coordinators: known, isQuiet: true, opened: opened)
                } header: {
                    ListHeading(title: "Quiet", count: groups.quiet.count)
                }
            }
            if !others.current.isEmpty {
                Section {
                    rows(others.current)
                } header: {
                    if !lists.coordinators.isEmpty {
                        ListHeading(title: "Other projects", count: others.current.count)
                    }
                }
            }
            if !others.archived.isEmpty {
                Section {
                    if showsArchived { rows(others.archived) }
                } header: {
                    ListHeading(title: "Archived projects", count: 0) {
                        ArchivedButton(count: others.archived.count, isOpen: $showsArchived)
                    }
                }
            }
        }
        .environment(
            \.commonBeginning, lists.coordinators.map(\.thread.title.withoutCoordinator).commonBeginning
        )
        .environment(\.pinDrag, pinned.isEmpty ? nil : pinDrag)
        #if targetEnvironment(macCatalyst)
            .listStyle(.sidebar)
        #else
            .listStyle(.insetGrouped)
        #endif
        .onGeometryChange(for: Sides.self) {
            Sides(leading: $0.safeAreaInsets.leading, trailing: $0.safeAreaInsets.trailing)
        } action: { sides = $0 }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .modifier(
            WaterProgress(
                pictures: pictures, ruler: ruler, measures: measures, sides: sides,
                sections: hasBand && !coordinators.isEmpty ? groups.sections : nil,
                above: pinned.count)
        )
        .task(id: WaterNeed(subject: subject, order: (pinned + coordinators).map(\.id))) {
            guard let water else { return pictures.clear() }
            await pictures.make(of: water, subject, order: (pinned + coordinators).map(\.id))
        }
        .onChange(of: water == nil) { _, isGone in
            isHoldingBack = !isGone && places.tab == .projects && !lists.coordinators.isEmpty
        }
        .onChange(of: places.tab) { isHoldingBack = false }
        .onDisappear { isHoldingBack = false }
        .modifier(
            OnChosen(tab: .projects) { id in
                guard let thread = board.threads.first(where: { $0.id == id }) else { return }
                if decisions.hasNews(thread, at: board.time) { read.insert(id) }
            })
        .onChange(of: places.tab) { _, tab in
            if tab != .projects, places.threads[.projects] == nil { read = [] }
        }
        .overlay {
            if lists.coordinators.isEmpty, others.isEmpty {
                ListStatus {
                    ContentUnavailableView("No projects", systemImage: AppTab.projects.symbol)
                }
            }
        }
    }

    private var hasBand: Bool { model.board.water.water != nil && !isHoldingBack }

    private var measures: WaterMeasures { WaterMeasures(scaledBy: min(1.6, unit)) }

    private var subject: WaterPictures.Subject {
        let measures = measures
        return WaterPictures.Subject(
            count: model.board.water.count,
            date: model.board.water.date(at: model.board.time),
            width: width + sides.leading + sides.trailing, scale: displayScale,
            tint: WaterTint(in: scheme), band: measures.water, bars: measures.bars,
            names: measures.names)
    }

    private func rows(_ projects: [ProjectSummary]) -> some View {
        ForEach(projects) { project in
            Button { places.begin(in: project.id, with: shell) } label: { ProjectRow(project: project) }
                .buttonStyle(.plain)
                .contextMenu { ProjectMenu(project: project, shell: shell) }
                .selectionDisabled()
        }
    }

    /// What waits for the person in each, the first one first.
    private func entries(
        _ attention: Attention?, of families: [ThreadFamily]
    ) -> [String: [Attention.Entry]] {
        let entries = (attention?.entries ?? []).sorted(by: Attention.Entry.comesBefore)
        return families.reduce(into: [:]) { all, family in
            all[family.id] = entries.filter { $0.belongs(to: family.id) }
        }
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

/// Shows the archived projects, or hides them.
private struct ArchivedButton: View {
    let count: Int
    @Binding var isOpen: Bool

    var body: some View {
        Button { withAnimation(.unlessStill()) { isOpen.toggle() } } label: { FoldLabel(count: count, isOpen: isOpen) }
            .buttonStyle(RoomyButtonStyle(height: RowSize.least))
            .padding(.vertical, -10)
            .accessibilityLabel("Archived projects")
            .accessibilityValue("\(count), \(isOpen ? "shown" : "hidden")")
            .accessibilityIdentifier("archived-projects")
    }
}

/// What holding a project without a coordinator offers.
struct ProjectMenu: View {
    @Environment(AppPlaces.self) private var places
    let project: ProjectSummary
    let shell: WebShell

    var body: some View {
        Button("New thread", systemImage: "square.and.pencil") { places.begin(in: project.id, with: shell) }
        Button("Show threads", systemImage: "bubble.left.and.bubble.right") {
            places.search(.project(id: project.id, name: project.name))
        }
    }
}

extension AppPlaces {
    /// Where a project's row leads: to who looks after it, or else to a new thread.
    func enter(project id: String, with shell: WebShell, open: (ThreadSummary) -> Void) {
        if let coordinator = shell.model.board.coordinator(ofProject: id) {
            open(coordinator)
        } else {
            begin(in: id, with: shell)
        }
    }

    /// To a new thread for that project.
    func begin(in project: String, with shell: WebShell) {
        shell.projectToBegin = project
        page = "/"
    }
}

/// What a list keeps clear of at its sides.
struct Sides: Equatable, Sendable {
    var leading = 0.0
    var trailing = 0.0
}

/// What the pictures of the water are made from.
private struct WaterNeed: Equatable {
    let subject: WaterPictures.Subject
    let order: [String]
}

/// All that's open, and the water of the last week below it.
private struct BandRow: View {
    @Environment(AppPlaces.self) private var places
    let water: Water?
    let count: Int
    /// Also those that wait for the person while others go on.
    let working: Int
    let questions: Int
    let pictures: WaterPictures
    let above: Int
    let hasBand: Bool
    let measures: WaterMeasures
    let ruler: ListRuler
    let sides: Sides

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // The water shows it, and the rows and cards what's asked.
            if !hasBand {
                HStack(spacing: 8) {
                    words
                    Spacer(minLength: 0)
                    if questions > 0 { questionButton }
                }
                .padding(.horizontal, 20)
                .frame(minHeight: RowSize.least)
            }
            if hasBand {
                WaterBand(band: pictures.band, strip: pictures.strip, measures: measures, above: above,
                    top: ruler.top)
                    .padding(.leading, -sides.leading)
                    .padding(.trailing, -sides.trailing)
                    .background { ListRuler.Mark(ruler: ruler) }
                    .overlay {
                        if let water {
                            Color.clear.allowsHitTesting(false)
                                .accessibilityElement()
                                .accessibilityAddTraits(.isStaticText)
                                .accessibilityLabel(spoken(water))
                        }
                    }
            }
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .selectionDisabled()
    }

    /// What the drawing would show.
    private var words: some View {
        Text(Word.atWork(working))
            .foregroundStyle(Shade.softWords)
            .accessibilityLabel("\(count == 1 ? "1 coordinator" : "\(count) coordinators"), \(Word.atWork(working))")
    }

    private func spoken(_ water: Water) -> String {
        let now = pictures.band?.date ?? .now
        return "\(water.open(at: now)) open, \(water.change(at: now))"
    }

    private var questionButton: some View {
        Button { places.choose(.inbox) } label: {
            HStack(spacing: 4) {
                Image(systemName: Attention.Entry.Kind.question.symbol).signed(in: .asking)
                Text(questions, format: .number).monospacedDigit()
            }
            .bold()
            .foregroundStyle(Shade.asking.inWriting)
            .frame(minWidth: RowSize.least, minHeight: RowSize.least, alignment: .trailing)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(questions == 1 ? "1 open question" : "\(questions) open questions")
        .accessibilityHint("Shows the Inbox")
    }
}
