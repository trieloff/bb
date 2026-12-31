import SwiftUI

/// The open header of a thread: its pictures, what it's called and belongs to, how it
/// stands, and what can be done with it. It lies over the messages, which stay where
/// they are.
struct ThreadHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.sky) private var sky
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.floatingRoom) private var floatingRoom
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    let shell: WebShell
    let thread: ThreadReference
    /// What the band behind it has.
    let held: Cover
    let look: SkyLook
    /// The window's, with what the bars take of it.
    let room: CGSize
    let insets: EdgeInsets
    @State private var facts = ThreadFacts()
    @State private var prompt: ThreadPrompt?
    @State private var asked: FamilyPull?
    @State private var isChoosing = false
    @State private var show = PictureShow()
    /// Looks for the pictures that the cover doesn't have.
    @State private var finding: Task<Void, Never>?
    /// Its pictures as of when it was opened.
    @State private var opened: Cover?

    private static let margin = 20.0

    private var board: ThreadBoard { model.board }
    private var cover: Cover { opened ?? board.covers.covers[thread.threadID] ?? held }
    private var colours: SkyColours { SkyColours(hue: held.hue) }
    private var drawing: ThreadDrawing { board.drawing(of: thread.threadID) }
    /// Beside each other, as on a phone on its side.
    private var isWide: Bool { verticalSizeClass == .compact }
    /// What the sidebars keep free, where it hangs between them.
    private var side: Double { floatingRoom?.side ?? 0 }
    private var trailing: Double { floatingRoom == nil ? insets.trailing : 0 }

    var body: some View {
        let summary = board.thread(thread.threadID)
        Group {
            if isWide { wide(summary) } else { tall(summary) }
        }
        .clipShape(shape)
        .background { shape.fill(colours.tint).shadow(color: .black.opacity(0.28), radius: 20, y: 12) }
        .modifier(MergePrompt(facts: facts, asked: $asked))
        .modifier(ThreadActionPrompts(prompt: $prompt) { _, _ in leave() })
        .presentsSheet(isPresented: $isChoosing) {
            CoverSheet(thread: thread, cover: cover) { chosen in
                opened = chosen
                look.take(chosen)
            }
            .environment(\.sky, colours)
        }
        .opensPictures(in: show)
        .onAppear { opened = cover }
        .onChange(of: show.isOpen) { _, isOpen in if !isOpen { finding?.cancel() } }
        .task(id: thread.threadID) {
            await facts.load(
                thread.threadID, summary?.environmentIDs ?? [], model.session(for: shell.profile))
            if let summary, let changes = facts.changes { board.news.learn(changes, of: summary) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("thread-header")
        .accessibilityAction(.escape, close)
        .accessibilityAddTraits(.isModal)
    }

    private var shape: UnevenRoundedRectangle {
        let radius = side > 0 ? FloatingRoom.corner : 0
        return .init(bottomLeadingRadius: radius, bottomTrailingRadius: radius, style: .continuous)
    }

    private func close() { look.isOpen = false }

    private func leave() {
        close()
        let isListed = board.thread(thread.threadID).map { $0.archivedAt == nil } ?? false
        if !isListed || places.isStacked { places.leave() }
    }

    // MARK: - Layout

    private func tall(_ summary: ThreadSummary?) -> some View {
        let most = room.height - insets.bottom - 60
        let width = room.width - 2 * side
        let height = min(
            Tiles.height(cover.own.count, width: width), room.height * Self.mostPictures)
        let whole = VStack(spacing: 0) {
            pictures(width: width, height: height)
            words(summary)
                .frame(maxWidth: ThreadColumn.measure)
                .padding(.leading, Self.margin)
                .padding(.trailing, Self.margin + trailing)
                .padding(.top, 16)
                .padding(.bottom, 12)
            if let water { foot(water, height: 50) } else { grip }
        }
        return ViewThatFits(in: .vertical) {
            whole.simultaneousGesture(closing)
            ScrollView { whole }
                #if !os(visionOS)
                    .scrollEdgeEffectHidden(true, for: .top)
                #endif
        }
        .frame(maxHeight: most, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: width)
    }

    /// As a share of the window's height: a square on a phone.
    private static let mostPictures = 0.465

    /// Where it scrolls, that comes first.
    private var closing: some Gesture {
        DragGesture(minimumDistance: 20).onEnded {
            if $0.predictedEndTranslation.height < -80 { close() }
        }
    }

    private func wide(_ summary: ThreadSummary?) -> some View {
        let height = min(room.height - insets.bottom - 24, room.width * 0.45)
        let side = height * height / max(1, Tiles.height(cover.own.count, width: height))
        let width = min(side, room.width * 0.48)
        return HStack(alignment: .top, spacing: 0) {
            pictures(width: width, height: height).simultaneousGesture(closing)
            ScrollView {
                VStack(spacing: 16) {
                    words(summary)
                    if let water { foot(water, height: 42).clipShape(.rect(cornerRadius: 8)) }
                }
                .padding(.leading, Self.margin)
                .padding(.trailing, Self.margin + trailing)
                .padding(.bottom, 16)
            }
            .contentMargins(.top, insets.top + 8, for: .scrollContent)
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: room.width, height: height)
    }

    private var pace: Pace? { board.pace(of: thread.threadID) }

    private var water: WaterPart? { board.water(of: [thread.threadID]) }

    /// What a coordinator had open in the last week.
    private func foot(_ water: WaterPart, height: Double) -> some View {
        WaterPiece(part: water, tint: colours.water(in: scheme))
            .frame(height: height)
            .accessibilityIdentifier("header-water")
    }

    private var grip: some View {
        Capsule().fill(.tertiary).frame(width: 36, height: 5).padding(.bottom, 7)
            .accessibilityHidden(true)
    }

    private func pictures(width: Double, height: Double) -> some View {
        ZStack(alignment: .topLeading) {
            if cover.own.isEmpty {
                Hill(threadID: thread.threadID, colours: colours)
            } else {
                HeaderTiles(
                    pictures: cover.own, colours: colours,
                    size: CGSize(width: width, height: height), open: open
                ) { picture in
                    chooseAsCover(picture)
                }
                if SkyBand.strip == 0 {
                    upperEdge(width: width, height: height).inFront(3)
                }
                if !isWide, let texture = drawing.texture.shown(contrast), texture != .ribs {
                    Textured(
                        drawing: drawing, place: .foot, colours: colours,
                        size: CGSize(width: width, height: TextureArt.footHeight)
                    ) {
                    }
                    .inFront(3)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(width: width, height: height)
        .clipped()
    }

    /// For the clock and the bar over the pictures.
    private func upperEdge(width: Double, height: Double) -> some View {
        let size = CGSize(width: width, height: min(height, insets.top + SkyBand.below))
        let frames = Tiles.frames(cover.own.count, in: CGSize(width: width, height: height))
        let tiles = zip(cover.own, frames).filter { $1.minY < size.height }
            .map { SkyArt.Tile(hash: $0.hash, frame: $1) }
        return Textured(drawing: drawing, place: .top, colours: colours, size: size, tiles: tiles) {
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.58), location: 0.1),
                    .init(color: .black.opacity(0.2), location: 0.65),
                    .init(color: .clear, location: 1),
                ], startPoint: .top, endPoint: .bottom)
        }
        .overlay(alignment: .bottom) {
            if drawing.texture.shown(contrast) == .ribs {
                Rectangle().fill(.white.opacity(0.35)).frame(height: 0.75)
            }
        }
        .allowsHitTesting(false)
    }

    /// All of them, to look at one after the other. The cover has only the first few, so the
    /// thread's others come after them as they're found.
    private func open(_ picture: Cover.Picture, _ look: UIImage?) {
        let title = board.title(of: thread) ?? ""
        let slides = cover.own.map {
            PictureShow.Slide(place: HeaderTiles.place, source: $0.hash, label: title)
        }
        let covers = board.covers
        let shapes = Dictionary(cover.own.map { ($0.hash, $0.width / max(1, $0.height)) }) { $1 }
        let conversation = shell.conversation.current.flatMap { $0.threadID == thread.threadID ? $0 : nil }
        show.open(HeaderTiles.slide(picture), among: slides, look: look) { source, isAsked in
            guard let shape = shapes[source] else { return await conversation?.fate(of: source, isAsked: isAsked) ?? .gone }
            guard let file = await covers.file(of: source) else { return .unreachable }
            return .there(file, shape: shape)
        }
        guard let conversation, (cover.total ?? 0) > slides.count else { return }
        finding?.cancel()
        finding = Task { [weak show] in
            await conversation.findPictures(
                besides: slides.map(\.id.source), from: covers,
                isWanted: { show.map { $0.slides.count < Self.fewPictures || $0.left < 4 } ?? true }
            ) { source in
                show?.add(.init(place: HeaderTiles.place, source: source))
            }
        }
    }

    /// More are only looked for as the person comes to them.
    private static let fewPictures = 20

    private var chooseAsCover: (Cover.Picture) -> (() -> Void)? {
        { picture in
            guard board.covers.canChoose else { return nil }
            return {
                Task {
                    if let reason = await board.covers.choose(
                        picture: picture.hash, for: thread.threadID)
                    {
                        board.actionFailure = reason
                    } else {
                        opened = board.covers.covers[thread.threadID]
                        look.take(opened)
                    }
                }
            }
        }
    }

    // MARK: - Words

    private func words(_ summary: ThreadSummary?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(board.title(of: thread) ?? shell.toolbar.header?.title ?? "")
                .font(.title2.bold())
                .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            HeaderOrigin(shell: shell, thread: thread, onLeave: close)
            if let line = summary.flatMap(factsLine) {
                line
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(Shade.softWords)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    .padding(.top, 2)
                    .tint(colours.ink)
                    .environment(\.openURL, OpenURLAction { _ in
                        close()
                        shell.side.openPictures(in: thread)
                        return .handled
                    })
                    .accessibilityIdentifier("thread-facts")
            }
            buttons(summary).padding(.top, 15)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func factsLine(_ summary: ThreadSummary) -> Text? {
        HeaderFacts(
            pulls: board.familyPulls(of: summary).map(\.pull),
            changes: facts.changes ?? board.news.changes[summary.id],
            issues: board.decisions?.coordinators[summary.id]?.metrics?.issues ?? 0,
            pace: pace?.caption,
            pictures: cover.total ?? cover.own.count,
            listed: shell.conversation.current?.showpieces.count { $0.isPicture } ?? 0,
            from: summary.createdAt, to: summary.updatedAt
        ).line
    }

    // MARK: - Buttons

    private func buttons(_ summary: ThreadSummary?) -> some View {
        let family = board.family(of: thread.threadID)
        let step = summary.flatMap(step)
        // Large words need all of the width.
        let isStacked = typeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            if let step {
                Button { take(step) } label: {
                    Label(step.title, sign: step.symbol).labelStyle(.titleAndIcon)
                }
                .buttonStyle(HeaderButtonStyle(ground: colours.main, words: colours.onMain))
                .accessibilityIdentifier("header-step")
            }
            others(family, besides: step)
        }
    }

    private func others(_ family: ThreadFamily?, besides step: HeaderStep?) -> some View {
        HStack(spacing: 12) {
            if let family {
                HeaderParking(family: family, hand: hand)
                .labelStyle(HeaderLabelStyle(showsTitle: step == nil))
                .buttonStyle(
                    HeaderButtonStyle(ground: .hollow, words: .words, isRound: step != nil))
            }
            if step == nil, family == nil { Spacer(minLength: 0) }
            ThreadMenuButton(shell: shell, thread: thread, hand: hand, first: menu) {
                Label("More", systemImage: "ellipsis").labelStyle(.iconOnly)
            }
            .buttonStyle(HeaderButtonStyle(ground: .hollow, words: .words, isRound: true))
        }
    }

    private var hand: ThreadHand {
        ThreadHand(board: board, prompt: $prompt) { _, _ in leave() }
    }

    private var menu: [UIAction] {
        var actions: [UIAction] = []
        if let origin = shell.origin(of: thread) {
            actions.append(shell.way(to: origin, from: thread, in: places))
        }
        if board.covers.canChoose {
            actions.append(
                UIAction(title: "Cover…", image: UIImage(systemName: "photo")) {
                    _ in isChoosing = true
                })
        }
        return actions
    }

    private func step(_ summary: ThreadSummary) -> HeaderStep? {
        let project = board.projects.first { $0.id == summary.projectID }
        let coordinator = board.decisions?.coordinators[summary.id]
        return HeaderStep(
            pulls: board.familyPulls(of: summary).filter {
                !facts.merging.contains($0.environmentID) && !facts.merged.contains($0.environmentID)
            },
            page: shell.conversation.current?.showpieces.first { $0.symbol == "macwindow" },
            changes: facts.changes ?? board.news.changes[summary.id],
            issues: coordinator?.metrics?.issues ?? 0, site: project?.page)
    }

    private func take(_ step: HeaderStep) {
        switch step {
        case .merge(let pull): asked = pull
        case .page(let page):
            close()
            shell.conversation.current?.look(at: page.entryID, isMessage: true)
        case .changes:
            close()
            shell.side.open(.changes, in: thread)
        case .pulls(let pulls):
            if let pull = pulls.first, pulls.count == 1 {
                openURL(pull.pull.url)
            } else {
                close()
                shell.side.open(.details, in: thread)
            }
        case .issues(_, let url), .site(let url): openURL(url)
        }
    }
}

/// What to do next with a thread: what a person would open it for.
enum HeaderStep: Equatable {
    case merge(FamilyPull)
    case page(Showpiece)
    case changes
    case pulls([FamilyPull])
    case issues(Int, URL)
    case site(URL)

    init?(
        pulls: [FamilyPull], page: Showpiece?, changes: ThreadFacts.Changes?, issues: Int, site: URL?
    ) {
        let open = pulls.filter { !$0.pull.isDone }
        if let ready = open.first(where: \.pull.canMerge) {
            self = .merge(ready)
        } else if let page {
            self = .page(page)
        } else if let changes, changes.files > 0 {
            self = .changes
        } else if !open.isEmpty {
            self = .pulls(open)
        } else if issues > 0, let site {
            self = .issues(issues, site.appending(path: "issues"))
        } else if let site {
            self = .site(site)
        } else {
            return nil
        }
    }

    var title: String {
        switch self {
        case .merge(let pull): "Merge #\(pull.pull.number)"
        case .page(let page): page.title
        case .changes: "Changes"
        case .pulls(let pulls): pulls.count == 1 ? "#\(pulls[0].pull.number)" : "Pull requests"
        case .issues(let count, _): count == 1 ? "Issue" : "Issues"
        case .site(let url): url.host() == "github.com" ? "GitHub" : "Repository"
        }
    }

    var symbol: String {
        switch self {
        case .merge: GitHubSign.pullMerged.symbol
        case .page: "macwindow"
        case .changes: "plus.forwardslash.minus"
        case .pulls(let pulls): (pulls.count == 1 ? pulls[0].pull.sign : .pull).symbol
        case .issues: GitHubSign.issue.symbol
        case .site: "globe"
        }
    }
}

/// How a thread stands, in one line: the first three there are.
struct HeaderFacts {
    var pulls: [PullRequest] = []
    var changes: ThreadFacts.Changes?
    var issues = 0
    var pace: String?
    var pictures = 0
    /// How many of them the details have.
    var listed = 0
    var from = Date.distantPast
    var to = Date.distantPast

    private static let most = 3

    var line: Text? {
        let parts = parts.prefix(Self.most)
        guard let first = parts.first else { return nil }
        return parts.dropFirst().reduce(first) { Text("\($0) · \($1)") }
    }

    private var parts: [Text] {
        let open = pulls.filter { $0.state == .open }.count
        let drafts = pulls.filter { $0.state == .draft }.count
        var parts: [Text] = []
        if open > 0 { parts.append(Text("\(open) PR\(open == 1 ? "" : "s")")) }
        if drafts > 0 { parts.append(Text("\(drafts) draft\(drafts == 1 ? "" : "s")")) }
        if let changes, let figure = ThreadFigure.changes(changes) {
            let numbers = figure.pieces.map { Text($0.text).foregroundStyle($0.shade ?? .words) }
            parts.append(Text("\(numbers[0]) \(numbers[1])"))
        }
        if issues > 0 { parts.append(Text("\(issues) issue\(issues == 1 ? "" : "s")")) }
        if let pace { parts.append(Text(pace)) }
        if pictures > 0 { parts.append(count) }
        if from > .distantPast { parts.append(Text(dates)) }
        return parts
    }

    /// Leads to them in the details if all of them are there.
    var leadsToPictures: Bool { pictures > 0 && listed >= pictures }

    private var count: Text {
        var words = AttributedString("\(pictures) picture\(pictures == 1 ? "" : "s")")
        if leadsToPictures { words.link = URL(string: "details:pictures") }
        return Text(words)
    }

    /// "19–26 Nov", or the one day.
    private var dates: String {
        guard to > from, !Calendar.current.isDate(from, inSameDayAs: to) else {
            return from.formatted(.dateTime.day().month(.abbreviated))
        }
        return (from..<to).formatted(.interval.day().month(.abbreviated))
    }
}

/// Puts the thread away, or gets it back. A coordinator stays, so it's only for a while.
private struct HeaderParking: View {
    @Environment(AppModel.self) private var model
    let family: ThreadFamily
    let hand: ThreadHand

    var body: some View { DeedButton(deed: deed) }

    private var deed: Deed {
        let isCoordinator = model.board.decisions?.coordinators[family.id] != nil
        return switch family.shelf.parking {
        case .settled: hand.unsettle(family)
        case .snoozed: hand.wake(family)
        case nil: isCoordinator ? hand.snooze(family) : hand.settle(family) { nil }
        }
    }
}

struct HeaderButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    let ground: Shade
    let words: Shade
    var isRound = false
    @ScaledMetric(relativeTo: .body) private var scaled = 50.0

    private var side: Double { min(scaled, 80) }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(words)
            .padding(.horizontal, isRound ? 0 : 16)
            .frame(maxWidth: isRound ? nil : .infinity)
            .frame(width: isRound ? side : nil, height: side)
            .background(ground, in: .capsule)
            .opacity(isEnabled ? 1 : 0.45)
            .givesWay(configuration.isPressed)
            .contentShape(.capsule)
            .lightsUp(in: .capsule)
    }
}

private struct HeaderLabelStyle: LabelStyle {
    let showsTitle: Bool

    func makeBody(configuration: Configuration) -> some View {
        if showsTitle {
            Label(configuration).labelStyle(.titleAndIcon)
        } else {
            Label(configuration).labelStyle(.iconOnly)
        }
    }
}

/// The pictures, each in its place from the start.
private struct HeaderTiles: View {
    static let place = "header"
    static func slide(_ picture: Cover.Picture) -> PictureShow.Slide.ID {
        .init(place: place, source: picture.hash)
    }

    let pictures: [Cover.Picture]
    let colours: SkyColours
    let size: CGSize
    let open: (Cover.Picture, UIImage?) -> Void
    /// Nil if it can't be chosen.
    let choose: (Cover.Picture) -> (() -> Void)?

    var body: some View {
        let frames = Tiles.frames(pictures.count, in: size)
        ZStack(alignment: .topLeading) {
            ForEach(Array(zip(pictures, frames).enumerated()), id: \.element.0.id) { index, tile in
                let (picture, frame) = tile
                CoverPicture(
                    hash: picture.hash, size: frame.size, ground: colours.hills[2].dark,
                    open: { open(picture, $0) }
                )
                .accessibilityLabel("Picture \(index + 1)")
                .grows(Self.slide(picture))
                .contentShape(.contextMenuPreview, .rect)
                .contextMenu {
                    if let choose = choose(picture) {
                        Button("Use as cover", systemImage: "photo", action: choose)
                    }
                }
                .offset(x: frame.minX, y: frame.minY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(pictures.count == 1 ? "1 picture" : "\(pictures.count) pictures")
    }
}

/// One of a cover's pictures, which fills its place.
struct CoverPicture: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale
    let hash: String
    let size: CGSize
    let ground: Color
    /// What a touch does, with the picture as far as it's there.
    var open: ((UIImage?) -> Void)?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let open {
                Button { open(image) } label: { picture.glowsInFront(in: .rect) }.buttonStyle(.plain)
            } else {
                picture
            }
        }
        .animation(.quick, value: image == nil)
        .task(id: hash) {
            // The picture's long side is larger than its place's.
            let side = min(900, max(size.width, size.height) * scale * 1.5)
            image = await model.board.covers.image(hash, fitting: side)
        }
    }

    private var picture: some View {
        ZStack {
            Rectangle().fill(ground)
            if let image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) }
        }
        .frame(width: size.width, height: size.height)
        .lightbox(image)
        .clipped()
        .contentShape(.rect)
    }
}
