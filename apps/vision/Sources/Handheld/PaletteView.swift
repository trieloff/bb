import SwiftUI

/// Has the palette over what's in the window, or over the page that lies on it.
struct PalettePlace: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.openURL) private var openURL
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    let shell: WebShell
    var isInSheet = false
    @State private var palette: Palette?
    @State private var source: PaletteSource?
    @State private var writer: Writer?
    @State private var prompt: ThreadPrompt?

    func body(content: Content) -> some View {
        content
            .overlay {
                if let palette {
                    PaletteView(palette: palette, close: close, open: open)
                }
            }
            .modifier(ThreadActionPrompts(prompt: $prompt) { _, _ in leave() })
            .onChange(of: isOpen) { _, isOpen in if isOpen { begin() } else { end() } }
            // Something else took the person elsewhere.
            .onChange(of: places.stop) { places.showsPalette = false }
            .onChange(of: places.page) { places.showsPalette = false }
            .background {
                if UIDevice.current.isRoomy, isInSheet == (places.page != nil) {
                    // bb's web app has these for its commands.
                    Button("Commands") { places.pressPalette() }
                        .keyboardShortcut("p", modifiers: [.command, .shift])
                        .opacity(0)
                        .accessibilityHidden(true)
                }
            }
    }

    private var isOpen: Bool { places.showsPalette && isInSheet == (places.page != nil) }

    // MARK: - Opening and closing

    private func begin() {
        writer = Writer.interrupt(in: shell.webView.window)
        let source = PaletteSource(shell: shell, places: places, isInSheet: isInSheet) {
            commands.all(isInSheet: isInSheet)
        }
        let palette = Palette(recents: source.recents, first: source.first) {
            await source.find($0, most: $1)
        }
        self.source = source
        self.palette = palette
        Task { await source.learn { palette.lookAgain() } }
    }

    private func end(goesOn: Bool = true) {
        palette = nil
        source = nil
        if goesOn { writer?.goOn() }
        writer = nil
    }

    private func close() { places.showsPalette = false }

    private var commands: PaletteCommands {
        PaletteCommands(
            model: model, places: places, shell: shell,
            hand: ThreadHand(board: model.board, prompt: $prompt) { _, _ in leave() }
        ) { thread in
            let reference = reference(to: thread)
            return ThreadExits(
                link: ServerAddress.pageURL(server: shell.profile.serverURL, path: reference.path),
                openURL: { openURL($0) },
                openInWindow: supportsMultipleWindows
                    ? { openWindow(id: WindowID.thread, value: reference) } : nil)
        }
    }

    private func reference(to thread: ThreadSummary) -> ThreadReference {
        ThreadReference(profileID: shell.profile.id, threadID: thread.id, projectID: thread.projectID)
    }

    /// As from a thread's header.
    private func leave() {
        guard let thread = places.thread else { return }
        if model.board.thread(thread.threadID)?.archivedAt != nil || places.isStacked { places.leave() }
    }

    // MARK: - Going there

    private func open(_ row: Palette.Row, isApart: Bool) {
        let writer = writer
        let command: PaletteCommand? =
            if case .command(let id) = row.aim {
                source?.commands.first { $0.id == id }
            } else {
                nil
            }
        // Another window or an alert takes the keyboard after it's given back, not before.
        end(goesOn: command?.isAside == true || isApart)
        close()
        switch row.aim {
        case .thread(let thread): open(thread, isApart: isApart, writer)
        case .project(let id):
            places.enter(project: id, with: shell) { open(reference(to: $0), isApart: isApart, writer) }
        case .command: command?.perform()
        case .search(let words):
            places.page = nil
            places.looksFor?(words)
        case .ask(let words):
            places.page = nil
            // There it shows how it goes, and what else was found.
            places.looksFor?(words)
            RecentSearches.shared.add(words)
            Task { await shell.ask(for: Searcher.Query(words), in: places) }
        }
    }

    private func open(_ thread: ThreadReference, isApart: Bool, _ writer: Writer?) {
        if isApart, supportsMultipleWindows {
            return openWindow(id: WindowID.thread, value: thread)
        }
        let isHere = !isInSheet && places.thread?.threadID == thread.threadID
        places.reveal(
            thread, isCoordinator: model.board.decisions?.coordinators[thread.threadID] != nil)
        if isHere {
            writer?.goOn()
        } else if writer?.isMessage == true {
            shell.composer(at: .thread(thread)).expectWriting()
        }
    }
}

/// Who knows what the palette lists.
@MainActor
final class PaletteSource {
    private let shell: WebShell
    private let places: AppPlaces
    private let isInSheet: Bool
    private let makeCommands: () -> [PaletteCommand]
    /// As of the first letter: until then nobody asks for them.
    private(set) lazy var commands = makeCommands()

    init(
        shell: WebShell, places: AppPlaces, isInSheet: Bool, commands: @escaping () -> [PaletteCommand]
    ) {
        self.shell = shell
        self.places = places
        self.isInSheet = isInSheet
        makeCommands = commands
    }

    private var board: ThreadBoard { shell.model.board }
    private var server: String { shell.profile.id }
    private var here: String? { isInSheet ? nil : places.thread?.threadID }

    /// The threads the window was in, and below them the ones read last anywhere.
    private lazy var visited: [ThreadReference] = {
        let journey = places.journey
        let own = journey.recent.filter { !journey.gone.contains($0.threadID) }
        let known = Set(own.map(\.threadID))
        let others = board.threads.filter { !known.contains($0.id) && $0.readAt != nil }
            .sorted { ($0.readAt ?? .distantPast) > ($1.readAt ?? .distantPast) }
            .prefix(Palette.most)
        return own
            + others.map { ThreadReference(profileID: server, threadID: $0.id, projectID: $0.projectID) }
    }()

    private lazy var coordinators = board.decisions?.coordinators(of: board.projects) ?? [:]

    private(set) lazy var recents: [Palette.Row] = {
        visited.compactMap { board.anyThread($0.threadID) }.prefix(Palette.most).map {
            row(of: $0, title: MarkedText($0.title, ranges: []))
        }
    }()

    /// The one before the thread that's in view.
    var first: Int {
        guard let here, case .thread(let thread) = recents.first?.aim else { return 0 }
        return thread.threadID == here ? 1 : 0
    }

    // MARK: - Finding

    /// Has bb's own code know what there is, and once that's asked for, the archived threads.
    func learn(then again: () -> Void) async {
        guard let engine = try? await TimelineEngine.forPrompts() else { return }
        try? await engine.learnPlaces(of: server, PalettePlaces(board.projects, board.decisions))
        again()
        await shell.learnArchived(with: engine)
        again()
    }

    func find(_ words: String, most: Int) async -> [Palette.Row] {
        let question = PromptQuestion([
            "server": .of(server), "query": .of(words), "threadId": .of(here),
            "recents": .of(visited.map(\.threadID)), "commands": .of(commands.map(\.name)),
            "most": .of(most),
        ])
        guard let engine = try? await TimelineEngine.forPrompts(),
            let hits = try? await engine.palette(question)
        else { return [] }
        return hits.compactMap(row)
    }

    private func row(of hit: PaletteHit) -> Palette.Row? {
        switch hit.kind {
        case .thread:
            if let thread = board.thread(hit.id) { return row(of: thread, title: hit.marked) }
            return Palette.Row(
                aim: .thread(
                    ThreadReference(profileID: server, threadID: hit.id, projectID: hit.projectId)),
                sign: .thread(id: hit.id, name: hit.title), title: hit.marked,
                place: hit.place, ending: hit.isArchived ? board.ending : nil)
        case .project:
            return Palette.Row(
                aim: .project(hit.id), sign: .project(id: hit.id, name: hit.title), title: hit.marked,
                note: hit.isArchived ? "Archived" : coordinators[hit.id] == nil ? "New thread" : nil)
        case .command:
            guard let command = commands.first(where: { $0.id == hit.id }) else { return nil }
            return Palette.Row(
                aim: .command(hit.id), sign: .symbol(command.symbol), title: hit.marked, note: command.keys)
        }
    }

    private func row(of thread: ThreadSummary, title: MarkedText) -> Palette.Row {
        Palette.Row(
            aim: .thread(
                ThreadReference(profileID: server, threadID: thread.id, projectID: thread.projectID)),
            sign: .thread(id: thread.id, name: thread.title),
            title: title, isNew: thread.isUnread && thread.archivedAt == nil,
            place: thread.projectName.isEmpty ? nil : thread.projectName,
            note: thread.archivedAt == nil ? thread.attentionAt.stamp(at: board.time) : nil,
            ending: thread.archivedAt == nil ? nil : board.ending)
    }
}

/// Floats near the top of the window, always as high as its rows need when it's full.
struct PaletteView: View {
    @ScaledMetric(relativeTo: .body) private var line = Self.usualLine
    let palette: Palette
    let close: () -> Void
    /// - Parameter isApart: whether it's to have a window of its own.
    let open: (_ row: Palette.Row, _ isApart: Bool) -> Void

    #if targetEnvironment(macCatalyst)
        private static let usualLine = 38.0
    #else
        private static let usualLine = 44.0
    #endif
    private static let width = 640.0
    private static let margin = 16.0
    private static let padding = 8.0
    private static let radius = 26.0
    private static let fewest = 3

    var body: some View {
        GeometryReader { window in
            let top = min(window.size.height * 0.12, 110)
            ZStack(alignment: .top) {
                Color.clear.contentShape(.rect).ignoresSafeArea().onTapGesture(perform: close)
                    .accessibilityHidden(true)
                panel
                    .frame(maxWidth: Self.width)
                    .padding(.horizontal, Self.margin)
                    .padding(.top, top)
            }
            .onChange(of: room(in: window.size.height - top), initial: true) { _, room in
                palette.makeRoom(for: room)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
    }

    private func room(in height: Double) -> Int {
        let rows = (height - line * 1.3 - 2 * Self.padding - Self.margin) / line
        return min(Palette.most, max(Self.fewest, Int(rows)))
    }

    private var panel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.title3).foregroundStyle(Shade.softWords)
                    .accessibilityHidden(true)
                PaletteField(palette: palette, onPress: press)
            }
            .padding(.horizontal, 18)
            .frame(height: line * 1.3)
            Divider().padding(.horizontal, 18)
            VStack(spacing: 0) {
                ForEach(palette.rows) { row in
                    PaletteRow(row: row, isChosen: row.id == palette.choice) { open(row, false) }
                        .frame(height: line)
                        .onContinuousHover(coordinateSpace: .global) { phase in
                            if case .active(let place) = phase { palette.point(at: row.id, place) }
                        }
                }
            }
            .frame(height: line * Double(palette.room), alignment: .top)
            .padding(Self.padding)
        }
        // Dark things behind it, such as a terminal, would leave a blot under the words.
        .background(
            Color(uiColor: .secondarySystemGroupedBackground).opacity(0.65),
            in: .rect(cornerRadius: Self.radius)
        )
        .floatingGlass(in: .rect(cornerRadius: Self.radius))
        .shadow(color: .black.opacity(0.18), radius: 30, y: 12)
        .contentShape(.rect(cornerRadius: Self.radius))
        // Without it, the name would be everything's in there.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("palette")
    }

    private func press(_ key: PaletteField.Key) {
        switch key {
        case .up: palette.move(by: -1)
        case .down: palette.move(by: 1)
        case .close: close()
        case .open, .openInWindow:
            Task {
                // It may be closed by then.
                if let row = await palette.settled() { open(row, key == .openInWindow) }
            }
        }
    }
}

private struct PaletteRow: View {
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .subheadline) private var signs = 26.0
    let row: Palette.Row
    let isChosen: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                sign.frame(width: signs)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(waiting ?? "")
                    .accessibilityHidden(waiting == nil)
                if row.isNew { NewsDot() }
                Text(row.title.attributed).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 0)
                if let place = row.place {
                    Text(place).font(.subheadline).foregroundStyle(Shade.softWords).lineLimit(1)
                }
                if row.note != nil || row.ending != nil {
                    HStack(spacing: 4) {
                        if let ending = row.ending { EndingLabel(ending: ending) }
                        if let note = row.note { Text(note) }
                    }
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Shade.softWords)
                    .fixedSize()
                    .frame(minWidth: 62, alignment: .trailing)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                isChosen ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("palette-row")
    }

    private var waiting: String? {
        guard case .thread(let id, _) = row.sign else { return nil }
        return model.board.thread(id).flatMap { model.board.standing(of: $0).spokenWaiting }
    }

    @ViewBuilder
    private var sign: some View {
        switch row.sign {
        case .thread(let id, let name):
            if let thread = model.board.thread(id) {
                StandingTile(thread: thread, side: 26, isQuiet: true)
            } else {
                ThreadTile(id: id, name: name, side: 26)
            }
        case .project(let id, let name): ProjectTile(id: id, name: name, side: 26)
        case .symbol(let name): Image(sign: name).foregroundStyle(Shade.softWords)
        }
    }
}
