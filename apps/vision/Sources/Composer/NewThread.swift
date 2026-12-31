import SwiftUI

/// A thread yet to start: where it runs and who answers in two rows of chips, then what it
/// may be about, and below that the box for its first message.
struct NewThreadScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    let shell: WebShell
    @State private var isChoosingBranch = false
    @State private var isAddingProject = false

    private var composer: Composer { shell.composer(at: .newThread) }

    var body: some View {
        GeometryReader { proxy in
            let width = min(ThreadColumn.measure, proxy.size.width - 2 * Self.margin)
            let wide = max(0, min(Self.measure, proxy.size.width - 2 * Self.margin))
            ScrollView {
                VStack(spacing: 10) {
                    if let start = composer.start {
                        if start.hasFailed {
                            failure(start)
                        } else {
                            let inset = (proxy.size.width - wide) / 2
                            ProjectChips(shell: shell, start: start, inset: inset) {
                                composer.requestFocus(false)
                                isAddingProject = true
                            }
                            StartChips(inset: inset) { settings(start) }
                            if let wall = composer.wall {
                                WallGrid(shell: shell, composer: composer, wall: wall, width: wide)
                                    .frame(width: wide)
                                    .padding(.top, 4)
                            }
                        }
                    }
                }
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            #if os(iOS)
                .scrollDismissesKeyboard(.interactively)
            #endif
            .safeAreaBar(edge: .bottom, spacing: 0) {
                MessageBox(shell: shell, place: .newThread)
                    .frame(width: max(0, width))
                    .padding(.vertical, 8)
                    .fadesWhatIsBehind()
            }
            .modifier(SuggestionPlace(shell: shell, place: .newThread))
            .modifier(ClosesShots(shell: shell, place: .newThread))
            .onChange(of: proxy.size.height, initial: true) { _, height in shell.room = height }
        }
        .task(id: shell.projectToBegin) { await open() }
        .task(id: composer.start?.projectID) {
            if let project = composer.start?.projectID { await composer.wall?.read(project) }
        }
        .task(id: scenePhase) {
            // Access may have changed in the system's settings meanwhile.
            if scenePhase == .active { await composer.wall?.shots.open() }
        }
        .onDisappear {
            // Left as it is, whatever is begun next would be a coordinator, or in another
            // thread's place.
            composer.start?.forgetWhatWasForOne()
            composer.wall?.shots.close()
        }
        .presentsSheet(isPresented: $isChoosingBranch) {
            if let start = composer.start { BranchPicker(start: start) }
        }
        .presentsSheet(isPresented: $isAddingProject) {
            let session = composer.server.session
            NewProjectSheet {
                try await ThreadBoard.send($0, session)
            } onAdd: { project in
                await composer.start?.open(project, isNew: true)
            }
        }
    }

    private func open() async {
        guard let start = composer.start, let project = shell.projectToBegin else {
            await composer.start?.open(nil)
            return
        }
        await start.open(project)
        // From here on it's for the person to choose.
        if !start.hasFailed, !Task.isCancelled, shell.projectToBegin == project {
            shell.projectToBegin = nil
        }
    }

    private static let margin = 16.0
    /// More tiles in a row are hard to look through.
    private static let measure = 1080.0

    private func failure(_ start: ThreadStart) -> some View {
        ContentUnavailableView {
            Label("Couldn’t reach bb", systemImage: "wifi.exclamationmark")
        } actions: {
            Button("Try again") { Task { await open() } }
        }
    }

    // MARK: - What there is to choose

    @ViewBuilder
    private func settings(_ start: ThreadStart) -> some View {
        if start.canMakeCoordinator { CoordinatorOption(start: start) }
        if let places = start.places {
            if places.environment == nil {
                Chip(title: "No machine", symbol: "exclamationmark.triangle")
            }
            setting("Place", "folder.badge.gearshape", places.places, places.place) {
                start.choose(place: $0)
            }
            setting("Worktree", "square.on.square", places.worktrees, places.worktree) {
                start.choose(worktree: $0)
            }
            setting("Machine", "desktopcomputer", places.machines, places.machine) {
                start.choose(machine: $0)
            }
            if places.hasBranch {
                Button {
                    composer.requestFocus(false)
                    isChoosingBranch = true
                } label: {
                    Chip(title: start.branch ?? "Default", symbol: "arrow.trianglehead.branch")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Branch")
                .accessibilityValue(start.branch ?? "Default")
            }
        }
        if let options = composer.options {
            setting("Agent", CallSign.ofAgent(options.providerId), options.providers, options.providerId) {
                composer.choose($0, as: .provider)
            }
            setting(
                "Model", "brain", options.models, options.model, more: options.moreModels
            ) { composer.choose($0, as: .model) }
            setting("Reasoning", "lightbulb", options.efforts, options.effort) {
                composer.choose($0, as: .effort)
            }
            setting("Permissions", "hand.raised", options.modes, options.mode) {
                composer.choose($0, as: .mode)
            }
            if let problem = options.problem {
                Chip(title: problem, symbol: "exclamationmark.triangle")
            }
        }
        if shell.phase == .ready {
            Button { shell.usesPageToBegin = true } label: {
                Chip(title: "More in bb", symbol: "macwindow")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("more-in-bb")
        }
    }

    /// Without a choice there's nothing, not even the gap beside it.
    @ViewBuilder
    private func setting(
        _ title: String, _ symbol: String, _ options: [PromptOption], _ chosen: String?,
        more: [PromptOption] = [], choose: @escaping (String) -> Void
    ) -> some View {
        if options.count + more.count > 1 {
            SettingMenu(title, symbol, options, chosen, more: more, choose: choose).equatable()
        }
    }
}

/// Chips in one row from edge to edge, which scrolls if they don't fit.
private struct StartChips<Chips: View>: View {
    /// What's free beside the first and the last.
    let inset: Double
    @ViewBuilder let chips: Chips

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) { chips }
        }
        .contentMargins(.horizontal, inset, for: .scrollContent)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

/// The projects used last, each a tap away, and the way to all of them.
struct ProjectChips: View {
    let shell: WebShell
    let start: ThreadStart
    let inset: Double
    /// Asks for the folder of a new one.
    let add: () -> Void

    private static let none = ThreadStart.Project.none
    /// Those that have their places, which they keep as long as the page is there.
    @State private var placed: [String] = []

    var body: some View {
        let tiles = tiles
        ScrollViewReader { row in
            StartChips(inset: inset) {
                // First, for the way there not to be out of view on an iPhone.
                if all.count > tiles.count {
                    AllProjectsMenu(
                        start: start, projects: start.projectsByName, chosen: start.projectID, add: add
                    ) {
                        SignChip(symbol: "ellipsis")
                    }
                    .equatable()
                } else {
                    Button(action: add) { SignChip(symbol: "folder.badge.plus") }
                        .accessibilityLabel("New project")
                }
                ForEach(tiles) { project in
                    let isChosen = project.id == start.projectID
                    Button { start.choose(project: project.id) } label: {
                        Chip(title: project.name, isChosen: isChosen) {
                            if project == Self.none {
                                Image(systemName: "folder.badge.minus")
                            } else {
                                ProjectDisc(id: project.id, name: project.name, side: 24)
                            }
                        }
                    }
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                    .accessibilityIdentifier("project")
                }
            }
            .buttonStyle(.plain)
            // One chosen in the menu may be out of view.
            .onChange(of: start.projectID, initial: true) { _, id in
                Task { withAnimation(.unlessStill(.large)) { row.scrollTo(id) } }
            }
        }
        // Before the lists are there, none has been used.
        .onChange(of: isKnown ? tiles.map(\.id) : [], initial: true) { _, ids in placed = ids }
    }

    private var isKnown: Bool { shell.model.board.hasLoaded || shell.profile.id != shell.model.activeProfileID }

    private var all: [ThreadStart.Project] {
        start.projects.filter { $0.id != Self.none.id } + [Self.none]
    }

    /// Those used last, by id. The app only knows them of one server.
    private var recent: [String] {
        guard shell.profile.id == shell.model.activeProfileID else { return [] }
        return shell.model.board.projects.recent.map(\.id)
    }

    /// The one chosen is among them, however long ago it was used.
    private var tiles: [ThreadStart.Project] {
        let projects = Dictionary(all.map { ($0.id, $0) }) { first, _ in first }
        return Self.arranged(
            all.dropLast().map(\.id), recent: recent, chosen: start.projectID, placed: placed,
            count: 7
        ).compactMap { projects[$0] } + [Self.none]
    }

    /// Whichever has a place keeps it. One that's chosen among all others gets the last one, or
    /// the first where none has any yet.
    static func arranged(
        _ projects: [String], recent: [String], chosen: String?, placed: [String], count: Int
    ) -> [String] {
        let there = Set(projects)
        var shown = Array(placed.filter(there.contains).prefix(count))
        let isNew = shown.isEmpty
        for id in recent.filter(there.contains) + projects where shown.count < count && !shown.contains(id) {
            shown.append(id)
        }
        if let chosen, there.contains(chosen), !shown.contains(chosen) {
            shown = isNew ? [chosen] + shown.dropLast() : shown.dropLast() + [chosen]
        }
        return shown
    }
}

/// One thing that's chosen, or can be.
private struct Chip<Sign: View>: View {
    let title: String
    var isChosen = false
    @ViewBuilder let sign: Sign

    var body: some View {
        HStack(spacing: 7) {
            sign.foregroundStyle(isChosen ? Shade.link : Shade.softWords)
            Text(title).foregroundStyle(Shade.words)
        }
        .font(.subheadline.weight(.medium))
        .lineLimit(1)
        .padding(.horizontal, 13)
        .frame(minHeight: BoxSize.target)
        .background(isChosen ? Shade.linkGround : Shade.paper, in: .capsule)
        .contentShape(.capsule)
        .lightsUp(in: .capsule)
        .fixedSize()
    }
}

/// A round one without words.
private struct SignChip: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Shade.softWords)
            .frame(width: BoxSize.target, height: BoxSize.target)
            .background(Shade.paper, in: .circle)
            .contentShape(.circle)
            .lightsUp(in: .circle)
    }
}

extension Chip where Sign == Image {
    fileprivate init(title: String, symbol: String, isChosen: Bool = false) {
        self.init(title: title, isChosen: isChosen) { Image(sign: symbol) }
    }
}

/// Has the thread look after its project, from a brief that's ready for it.
private struct CoordinatorOption: View {
    let start: ThreadStart
    @State private var isReading = false

    var body: some View {
        Button { start.wantsCoordinator.toggle() } label: {
            Chip(title: "Coordinator", symbol: Coordinator.symbol, isChosen: start.wantsCoordinator)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(start.wantsCoordinator ? .isSelected : [])
        .accessibilityIdentifier("coordinator")
        if start.wantsCoordinator {
            Button { isReading = true } label: {
                Chip(title: start.hasOwnBrief ? "Edited brief" : "Brief", symbol: "text.document")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("brief")
            .presentsSheet(isPresented: $isReading) { BriefPage(start: start) }
        }
    }
}

/// What a coordinator is told first, for the person to read and change.
private struct BriefPage: View {
    @Environment(\.dismiss) private var dismiss
    let start: ThreadStart
    @State private var text = ""

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 16)
                .accessibilityIdentifier("brief-text")
                .navigationTitle("Brief")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark", role: .cancel) { dismiss() }
                            .accessibilityIdentifier("close-brief")
                    }
                    if let usual = start.setup?.brief, text != usual {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Reset", systemImage: "arrow.counterclockwise") { text = usual }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", systemImage: "checkmark") {
                            start.brief = text
                            dismiss()
                        }
                        .disabled(text == start.brief)
                    }
                }
        }
        .onAppear { text = start.brief }
        #if os(visionOS)
            .frame(width: 640, height: 720)
        #endif
    }
}

extension ThreadStart.Project {
    fileprivate static let none = Self(id: ThreadReference.personalProjectID, name: "No project")
}

/// All projects from A to Z. An open menu that's made anew is back at its beginning, so
/// this one only is when there's something else in it, not each time the lists are read.
private struct AllProjectsMenu<Sign: View>: View, Equatable {
    @Environment(AppModel.self) private var model
    let start: ThreadStart
    let projects: [ThreadStart.Project]
    let chosen: String?
    let add: () -> Void
    @ViewBuilder let label: Sign
    /// Taken once: each that comes in later would have the menu made anew.
    @State private var signs: [String: UIImage] = [:]

    nonisolated static func == (one: Self, other: Self) -> Bool {
        one.start === other.start && one.projects == other.projects && one.chosen == other.chosen
    }

    var body: some View {
        Menu {
            ForEach(projects.filter { $0.id != ThreadStart.Project.none.id }) { item($0) }
            Divider()
            item(.none)
            Button("New project", systemImage: "folder.badge.plus", action: add)
        } label: {
            label
        }
        // Without it, it isn't a button to those who listen on Apple Vision Pro.
        .accessibilityLabel("All projects")
        .onChange(of: projects, initial: true) { takeSigns() }
    }

    private func takeSigns() {
        let pictures = model.board.projectPictures
        signs = projects.reduce(into: [:]) { signs, project in
            signs[project.id] = pictures.look(of: project.id, hue: ThreadLook.hue(of: project.name))?.sign
        }
    }

    private func item(_ project: ThreadStart.Project) -> some View {
        Toggle(
            isOn: Binding { project.id == chosen } set: { _ in start.choose(project: project.id) }
        ) {
            Label {
                Text(project.name)
            } icon: {
                if project == ThreadStart.Project.none {
                    Image(systemName: "folder.badge.minus")
                } else if let sign = signs[project.id] {
                    Image(uiImage: sign)
                } else {
                    Image(systemName: "folder")
                }
            }
        }
    }
}

/// One thing to choose, with what's chosen. Without a choice it isn't there. As with
/// `AllProjectsMenu`, it's only made anew when there's something else in it.
private struct SettingMenu: View, Equatable {
    let title: String
    let symbol: String
    let options: [PromptOption]
    let more: [PromptOption]
    let chosen: String?
    let choose: (String) -> Void

    init(
        _ title: String, _ symbol: String, _ options: [PromptOption], _ chosen: String?,
        more: [PromptOption] = [], choose: @escaping (String) -> Void
    ) {
        self.title = title
        self.symbol = symbol
        self.options = options
        self.more = more
        self.chosen = chosen
        self.choose = choose
    }

    nonisolated static func == (one: Self, other: Self) -> Bool {
        one.title == other.title && one.options == other.options && one.more == other.more
            && one.chosen == other.chosen
    }

    var body: some View {
        Menu {
            items(options)
            if !more.isEmpty { Menu("More") { items(more) } }
        } label: {
            Chip(
                title: (options + more).first { $0.id == chosen }?.title ?? title, symbol: symbol)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue((options + more).first { $0.id == chosen }?.title ?? "")
    }

    private func items(_ options: [PromptOption]) -> some View {
        ForEach(options) { option in
            Toggle(isOn: Binding { option.id == chosen } set: { _ in choose(option.id) }) {
                Text(option.title)
                if let detail = option.detail { Text(detail) }
            }
            .disabled(option.isDisabled)
        }
    }
}

/// The branches of a project, to begin from one of them.
private struct BranchPicker: View {
    @Environment(\.dismiss) private var dismiss
    let start: ThreadStart
    @State private var query = ""
    @State private var branches: [String]?

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty { row("Default", isChosen: start.branch == nil) { start.choose(branch: nil) } }
                ForEach(branches ?? [], id: \.self) { branch in
                    row(branch, isChosen: start.branch == branch) { start.choose(branch: branch) }
                }
            }
            .overlay {
                if branches == nil {
                    PatientProgress()
                } else if branches?.isEmpty == true, !query.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle("Branch")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        #if os(visionOS)
            .frame(width: 520, height: 640)
        #endif
        .task(id: query) {
            if branches != nil { try? await Task.sleep(for: .milliseconds(200)) }
            guard !Task.isCancelled else { return }
            let found = await start.branches(query)
            if !Task.isCancelled { branches = found }
        }
    }

    private func row(_ name: String, isChosen: Bool, choose: @escaping () -> Void) -> some View {
        Button {
            choose()
            dismiss()
        } label: {
            HStack {
                Text(name).foregroundStyle(Shade.words)
                Spacer(minLength: 0)
                if isChosen {
                    Image(systemName: "checkmark").bold().foregroundStyle(Shade.link)
                }
            }
            .frame(minHeight: Reach.hand)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
