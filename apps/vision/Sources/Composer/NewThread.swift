import SwiftUI

/// A thread yet to start: where it runs and who answers, and below that the box for
/// its first message.
struct NewThreadScreen: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let shell: WebShell
    @State private var isChoosingBranch = false
    @State private var isAddingProject = false

    private var composer: Composer { shell.composer(at: .newThread) }

    var body: some View {
        GeometryReader { proxy in
            let width = min(ThreadColumn.measure, proxy.size.width - 2 * Self.margin)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let start = composer.start {
                        if start.hasFailed {
                            failure(start)
                        } else {
                            ProjectTiles(shell: shell, start: start, columns: columns(width)) {
                                composer.requestFocus(false)
                                isAddingProject = true
                            }
                            if start.canMakeCoordinator { CoordinatorOption(start: start) }
                            rows(start)
                        }
                    }
                }
                .frame(width: max(0, width))
                .padding(.vertical, 16)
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
        // Left on, it would make one of whatever is begun next.
        .onDisappear { composer.start?.forgetCoordinator() }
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

    private func columns(_ width: Double) -> Int {
        typeSize.isAccessibilitySize ? 1 : width >= 560 ? 3 : 2
    }

    private func failure(_ start: ThreadStart) -> some View {
        ContentUnavailableView {
            Label("Couldn’t reach bb", systemImage: "wifi.exclamationmark")
        } actions: {
            Button("Try again") { Task { await open() } }
        }
    }

    // MARK: - What there is to choose

    private func rows(_ start: ThreadStart) -> some View {
        DetailsGroup {
            if let places = start.places {
                if places.environment == nil {
                    SettingLabel(
                        title: "No machine", symbol: "exclamationmark.triangle", value: nil)
                }
                SettingMenu("Place", "folder.badge.gearshape", places.places, places.place) {
                    start.choose(place: $0)
                }
                .equatable()
                SettingMenu("Worktree", "square.on.square", places.worktrees, places.worktree) {
                    start.choose(worktree: $0)
                }
                .equatable()
                SettingMenu("Machine", "desktopcomputer", places.machines, places.machine) {
                    start.choose(machine: $0)
                }
                .equatable()
                if places.hasBranch {
                    Button {
                        composer.requestFocus(false)
                        isChoosingBranch = true
                    } label: {
                        SettingLabel(
                            title: "Branch", symbol: "arrow.trianglehead.branch",
                            value: start.branch ?? "Default")
                    }
                    .buttonStyle(.plain)
                }
            }
            if let options = composer.options {
                SettingMenu("Agent", "cpu", options.providers, options.providerId) {
                    composer.choose($0, as: .provider)
                }
                .equatable()
                SettingMenu(
                    "Model", "brain", options.models, options.model, more: options.moreModels
                ) { composer.choose($0, as: .model) }
                .equatable()
                SettingMenu("Reasoning", "lightbulb", options.efforts, options.effort) {
                    composer.choose($0, as: .effort)
                }
                .equatable()
                SettingMenu("Permissions", "hand.raised", options.modes, options.mode) {
                    composer.choose($0, as: .mode)
                }
                .equatable()
                if let problem = options.problem {
                    SettingLabel(title: problem, symbol: "exclamationmark.triangle", value: nil)
                }
            }
            if shell.phase == .ready {
                Button { shell.usesPageToBegin = true } label: {
                    SettingLabel(title: "More in bb", symbol: "macwindow", value: nil)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("more-in-bb")
            }
        }
    }
}

/// The projects used last, each a tap away, and the way to all of them.
struct ProjectTiles: View {
    let shell: WebShell
    let start: ThreadStart
    let columns: Int
    /// Asks for the folder of a new one.
    let add: () -> Void

    private static let none = ThreadStart.Project.none
    /// Those that have their places, which they keep as long as the page is there.
    @State private var placed: [String] = []

    var body: some View {
        let tiles = tiles
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns),
                spacing: 10
            ) {
                ForEach(tiles) { project in
                    let isChosen = project.id == start.projectID
                    Button { start.choose(project: project.id) } label: {
                        label(project.name, isChosen: isChosen) {
                            if project == Self.none {
                                Image(systemName: "folder.badge.minus")
                            } else {
                                ProjectTile(id: project.id, name: project.name, side: 26)
                            }
                        }
                    }
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                    .accessibilityIdentifier("project")
                }
                if all.count > tiles.count {
                    AllProjectsMenu(
                        start: start, projects: start.projectsByName, chosen: start.projectID, add: add
                    ) {
                        label("All projects") { Image(systemName: "ellipsis") }
                    }
                    .equatable()
                } else {
                    Button(action: add) {
                        label("New project") { Image(systemName: "folder.badge.plus") }
                    }
                }
            }
            .buttonStyle(.plain)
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
            count: columns > 2 ? 7 : 4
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

    private func label(
        _ name: String, isChosen: Bool = false, @ViewBuilder sign: () -> some View
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return HStack(spacing: 10) {
            sign()
                .foregroundStyle(isChosen ? Shade.link : Shade.softWords)
                .frame(minWidth: 26)
            Text(name).foregroundStyle(Shade.words)
                .lineLimit(1).minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            if isChosen {
                Image(systemName: "checkmark").bold().foregroundStyle(Shade.link)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: BoxSize.target + 4)
        .background(isChosen ? Shade.linkGround : Shade.paper, in: shape)
        .contentShape(shape)
        .lightsUp(in: shape)
    }
}

/// Has the thread look after its project, from a brief that's ready for it.
private struct CoordinatorOption: View {
    @Bindable var start: ThreadStart
    @State private var isReading = false

    var body: some View {
        DetailsGroup {
            Toggle(isOn: $start.wantsCoordinator.animation()) {
                HStack(spacing: 12) {
                    Image(systemName: Coordinator.symbol).foregroundStyle(Shade.softWords)
                        .frame(width: 22)
                    Text("Coordinator").foregroundStyle(Shade.words).lineLimit(1)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: BoxSize.target + 4)
            .accessibilityIdentifier("coordinator")
            if start.wantsCoordinator {
                Button { isReading = true } label: {
                    SettingLabel(
                        title: "Brief", symbol: "text.document",
                        value: start.hasOwnBrief ? "Edited" : "Default")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("brief")
            }
        }
        .presentsSheet(isPresented: $isReading) { BriefPage(start: start) }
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
            signs[project.id] = pictures.look(of: project.id, hue: Cover.hue(of: project.name))?.sign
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
        if options.count + more.count > 1 {
            Menu {
                items(options)
                if !more.isEmpty { Menu("More") { items(more) } }
            } label: {
                SettingLabel(
                    title: title, symbol: symbol,
                    value: (options + more).first { $0.id == chosen }?.title ?? "Choose")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue((options + more).first { $0.id == chosen }?.title ?? "")
        }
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

private struct SettingLabel: View {
    let title: String
    let symbol: String
    let value: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Shade.softWords)
                .frame(width: 22)
            Text(title).foregroundStyle(Shade.words).lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: 6)
            if let value {
                Text(value).foregroundStyle(Shade.softWords).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.bold())
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: BoxSize.target + 4)
        .contentShape(.rect)
        .lightsUp(in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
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
                    ProgressView()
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
