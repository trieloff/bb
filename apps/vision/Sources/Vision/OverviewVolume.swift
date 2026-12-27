import RealityKit
import SwiftUI

/// The coordinators in the room. The nearer one stands, the more it wants of the
/// person. A tap opens one: its threads stand behind, and what each made lies before
/// it, to be picked up.
struct OverviewVolume: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var scene = OverviewScene()
    @State private var works = Works()
    /// The coordinator that's open, and what's in hand.
    @State private var opened: String?
    @State private var held: Work.ID?

    /// In meters.
    static let size = Size3D(width: 0.9, height: 0.4, depth: 0.46)

    private var board: ThreadBoard { model.board }

    var body: some View {
        let stations = Station.stations(of: board).map { station in
            station.bringingForward(
                Table.entries(of: station, on: board).compactMap { board.thread($0.threadID) })
        }
        let open = stations.first { $0.id == opened }
        let table = open.map { Table(of: $0, on: board, works) }
        let inHand = table?.works.first { $0.id == held }
        // Read here, for the volume to be drawn again when they change.
        let items = pieces(stations, open, table, inHand)
        let poses = poses(stations, open, table, inHand)
        let awake = stations.filter { distance(of: $0) != .far }.flatMap(\.family)
        RealityView { content in
            content.add(scene.root)
            scene.activation = content.subscribe(to: AccessibilityEvents.Activate.self) { event in
                scene.activate(event.entity)
            }
        } update: { _ in
            scene.onActivate = { activate($0, held: inHand) }
            scene.sync(items, poses: poses, animates: !reduceMotion)
        }
        .gesture(TapGesture().targetedToAnyEntity().onEnded { scene.activate($0.entity) })
        .overlay {
            if stations.isEmpty { empty }
        }
        .ornament(attachmentAnchor: .scene(.bottomFront), contentAlignment: .top) {
            if board.desk.undoable != nil || open != nil {
                OverviewBar(
                    station: open, work: inHand,
                    onBack: { if inHand != nil { held = nil } else { opened = nil } },
                    onOpen: { if let open { follow(inHand, of: open) } })
            }
        }
        .task { await board.watch() }
        .task(id: Need(awake)) {
            // The rows of the list have the same pictures.
            for thread in awake {
                guard !Task.isCancelled else { return }
                await board.news.readPicture(of: thread)
            }
        }
        .task(id: Need(open?.family ?? [])) {
            let family = open?.family ?? []
            works.forget(allBut: Set(family.map(\.id)))
            await works.read(family, on: board)
        }
        .task(id: table?.entries.map(\.id)) {
            for entry in table?.entries ?? [] where entry.hasPictures {
                await board.designs.fetch(entry, from: board)
                await works.readDesigns(of: entry, on: board)
            }
        }
        // Closing the window from its own bar only sends it to the background.
        .onChange(of: scenePhase, initial: true) { _, phase in
            model.isOverviewOpen = phase != .background
        }
        .onDisappear { model.isOverviewOpen = false }
    }

    /// Reading begins again when one of the threads has news.
    private struct Need: Equatable {
        let threads: [String]
        let dates: [Date]

        init(_ threads: [ThreadSummary]) {
            self.threads = threads.map(\.id)
            dates = threads.map(\.attentionAt)
        }
    }

    /// It's quiet only once a list came and has nothing in it.
    private var empty: some View {
        Group {
            if model.activeProfile == nil {
                ContentUnavailableView("Add a server first", systemImage: "server.rack")
            } else {
                ListStatus {
                    if board.knowsCoordinators {
                        ContentUnavailableView("All quiet", systemImage: "square.stack.3d.up")
                    } else {
                        ContentUnavailableView(
                            "Couldn’t load coordinators", systemImage: "wifi.exclamationmark")
                    }
                }
            }
        }
        .frame(width: 420, height: 260)
        .glassBackgroundEffect()
    }

    // MARK: - What stands where

    private func poses(
        _ stations: [Station], _ open: Station?, _ table: Table?, _ inHand: Work?
    ) -> [Shelf.Piece: Shelf.Pose] {
        guard let open, let table else {
            return Shelf.poses(of: stations.map { ($0.id, distance(of: $0)) })
        }
        let resting = open.company.filter { $0.state == .idle || $0.state == .unread }
        return Shelf.poses(
            of: stations.map(\.id), open: open.id, columns: table.columns,
            resting: Set(resting.map(\.id)), held: inHand?.id)
    }

    private func pieces(
        _ stations: [Station], _ open: Station?, _ table: Table?, _ inHand: Work?
    ) -> [OverviewScene.Item] {
        var items = stations.map { item($0, isOpen: $0.id == open?.id) }
        guard let open, let table else { return items }
        for worker in open.company {
            let asks = table.entries.contains { $0.threadID == worker.id } || worker.state == .needsYou
            let isAtRest = worker.state == .idle || worker.state == .unread
            let face = SlabFace(
                content: .thread(title: worker.title, line: worker.state.label, picture: nil),
                isBright: asks, asks: asks)
            items.append(
                .init(
                    piece: .worker(worker.id), origin: .station(open.id), title: worker.title,
                    face: face, finish: asks ? .bright : isAtRest ? .dim : .calm,
                    value: worker.state.label))
        }
        for work in table.works {
            items.append(
                .init(
                    piece: .work(work.id), origin: .worker(work.threadID), title: work.title,
                    face: face(of: work, isHeld: work.id == inHand?.id), finish: .paper))
        }
        return items
    }

    private func item(_ station: Station, isOpen: Bool) -> OverviewScene.Item {
        let entry = waiting(of: station).first
        let asks = distance(of: station) == .near
        let isBright = asks || isOpen
        // Designs are chosen from once it's open, with all of them in view.
        let canAnswer = asks && entry?.hasPictures == false
        let picture = station.family.lazy.compactMap { board.news.pictures.images[$0.id] }.first
        let line =
            asks
            ? entry?.text ?? station.state.label
            : isOpen ? station.coordinator?.headline ?? station.state.label : "At work"
        var face = SlabFace(
            content: .thread(title: station.title, line: line, picture: isOpen ? nil : picture),
            isBright: isBright, asks: asks)
        if canAnswer, let entry {
            face.choices = Self.choices(for: entry)
            face.onChoose = { choose($0, for: entry) }
        }
        return .init(
            piece: .station(station.id), title: station.title, face: face,
            finish: isBright ? .bright : .calm,
            value: [station.state.label, station.summary].filter { !$0.isEmpty }
                .joined(separator: ", "))
    }

    private func face(of work: Work, isHeld: Bool) -> SlabFace {
        let content: SlabFace.Content =
            switch work.kind {
            case .pull(let pull): .pull(pull)
            case .page(let page):
                if isHeld, let session = board.session {
                    .livePage(page, threadID: work.threadID, projectID: work.projectID, session)
                } else {
                    .page(title: page.name, symbol: "macwindow")
                }
            case .design, .picture: works.images[work.id].map(SlabFace.Content.picture) ?? .waiting
            }
        return SlabFace(content: content, magnification: isHeld ? Shelf.handScale : 1)
    }

    /// What stands still or is asked. What could start, and what only the person can
    /// do, has time.
    private func waiting(of station: Station) -> [Attention.Entry] {
        Table.entries(of: station, on: board).filter { $0.rank <= 2 }
    }

    private func distance(of station: Station) -> Shelf.Distance {
        station.distance(
            isAwaited: board.desk.attention == nil ? nil : !waiting(of: station).isEmpty)
    }

    // MARK: - What the person does

    private func activate(_ piece: Shelf.Piece, held inHand: Work?) {
        switch piece {
        case .station(let id):
            held = nil
            opened = opened == id ? nil : id
        case .work(let id): held = inHand?.id == id ? nil : id
        case .worker(let id):
            guard let thread = board.thread(id) else { return }
            go(to: thread.id, in: thread.projectID)
        }
    }

    /// The answers there's room for. One without any is given in the thread.
    private static func choices(for entry: Attention.Entry) -> [SlabFace.Choice] {
        let direct = entry.choices.filter { if case .answer = $0.effect { true } else { false } }
        let shown = direct.count <= 3 && !direct.isEmpty ? direct : []
        // A plan is read first, and a key is typed in.
        guard !shown.isEmpty, entry.kind != .plan, entry.kind != .secret else {
            return [.init(id: OverviewBar.thread, title: "Answer", isMain: true)]
        }
        return shown.map { .init(id: $0.id, title: $0.short ?? $0.title, isMain: $0.isMain) }
    }

    private func choose(_ id: String, for entry: Attention.Entry) {
        guard let choice = entry.choices.first(where: { $0.id == id }),
            case .answer(let answer) = choice.effect
        else {
            return go(to: entry.threadID, in: entry.projectID, showsCard: entry.isOnCard)
        }
        Task { await board.answer(answer, to: entry, saying: choice.receipt) }
    }

    /// To where the thing in hand comes from. A design is chosen.
    private func follow(_ work: Work?, of station: Station) {
        switch work?.kind {
        case .design(let entry, let index):
            held = nil
            let value = entry.options[index].value
            let choice = entry.choices.first {
                if case .answer(let answer) = $0.effect { answer.values == [value] } else { false }
            }
            choose(choice?.id ?? OverviewBar.thread, for: entry)
        case .pull(let pull): openURL(pull.url)
        case .picture, .page:
            if let work { go(to: work.threadID, in: work.projectID) }
        case nil:
            guard let thread = station.thread ?? station.workers.first else { return }
            go(to: thread.id, in: thread.projectID)
        }
    }

    /// In the main window, whose toolbar gives the thread one of its own.
    private func go(to threadID: String, in projectID: String, showsCard: Bool = false) {
        guard let profile = model.activeProfileID else { return }
        let thread = ThreadReference(profileID: profile, threadID: threadID, projectID: projectID)
        model.requestedPage = .init(path: thread.path, showsCard: showsCard)
        openWindow(id: WindowID.main)
    }
}

extension Station {
    /// The threads whose things are shown: the coordinator's own first.
    var family: [ThreadSummary] { [thread].compactMap(\.self) + company }
}

/// What's laid out for the coordinator that's open.
@MainActor
private struct Table {
    let entries: [Attention.Entry]
    let works: [Work]
    let columns: [Shelf.Column]

    /// How much may lie before one thread.
    private static let most = 4

    static func entries(of station: Station, on board: ThreadBoard) -> [Attention.Entry] {
        let ids = Set(([station.thread].compactMap(\.self) + station.workers).map(\.id))
        return (board.desk.attention?.entries ?? [])
            .filter { ids.contains($0.threadID) || $0.coordinator?.threadID == station.id }
            .sorted(by: Attention.Entry.comesBefore)
    }

    init(of station: Station, on board: ThreadBoard, _ found: Works) {
        let entries = Self.entries(of: station, on: board)
        self.entries = entries
        var works: [Work] = []
        var columns: [Shelf.Column] = []
        // Threads can share a branch, and with it the pull request.
        var pulls: Set<URL> = []
        for thread in station.family {
            let isOwn = thread.id == station.thread?.id
            let designs = entries.filter { $0.threadID == thread.id && $0.hasPictures }.prefix(1)
                .flatMap { entry in
                    entry.options.indices.map {
                        Work(threadID: thread.id, projectID: thread.projectID, kind: .design(entry, $0))
                    }
                }
            let open = board.pullRequests(of: thread)
                .filter { ($0.state == .open || $0.state == .draft) && pulls.insert($0.url).inserted }
                .map { Work(threadID: thread.id, projectID: thread.projectID, kind: .pull($0)) }
            let rest = (open + (found.found[thread.id] ?? [])).prefix(Self.most)
            works += designs + rest
            guard !isOwn || !designs.isEmpty || !rest.isEmpty else { continue }
            columns.append(
                .init(
                    worker: isOwn ? nil : thread.id, designs: designs.map(\.id),
                    works: rest.map(\.id)))
        }
        self.works = works
        self.columns = columns
    }
}

/// The way back and to the thread, below the volume, and for a moment the way to take
/// back an answer.
private struct OverviewBar: View {
    @Environment(AppModel.self) private var model
    let station: Station?
    let work: Work?
    let onBack: () -> Void
    let onOpen: () -> Void

    /// Stands for giving the answer in the thread.
    static let thread = "thread"

    var body: some View {
        HStack(spacing: 16) {
            if station != nil {
                Button("Back", systemImage: "chevron.backward", action: onBack)
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.circle)
            }
            if let undoable = model.board.desk.undoable {
                Text(undoable.text).lineLimit(1)
                Button("Undo") { Task { await model.board.desk.undo() } }
            } else if let work {
                Text(work.title).lineLimit(1)
                Button(action: onOpen) { Text(title(for: work)) }
            } else if let station {
                if let coordinator = station.coordinator {
                    ForEach(CoordinatorFigures(coordinator: coordinator).counts) { CountLabel(count: $0) }
                }
                Button("Open", action: onOpen)
            }
        }
        // As wide as what's in it, also when that changes.
        .fixedSize()
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 60)
        .glassBackgroundEffect()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview-bar")
    }

    private func title(for work: Work) -> String {
        if case .design = work.kind { "Choose" } else { "Open" }
    }
}

/// Keeps one slab for each piece, and moves it when its place changes.
@MainActor
final class OverviewScene {
    struct Item {
        let piece: Shelf.Piece
        /// What it comes out of.
        var origin: Shelf.Piece?
        let title: String
        let face: SlabFace
        let finish: Slab.Finish
        var value = ""
    }

    let root = Entity()
    var onActivate: ((Shelf.Piece) -> Void)?
    var activation: EventSubscription?
    private var slabs: [Shelf.Piece: Slab] = [:]
    private var pieces: [ObjectIdentifier: Shelf.Piece] = [:]

    init() {
        for step in Shelf.steps { root.addChild(Self.step(step)) }
    }

    func sync(_ items: [Item], poses: [Shelf.Piece: Shelf.Pose], animates: Bool) {
        let isFirst = slabs.isEmpty
        let shown = Set(items.map(\.piece)).intersection(poses.keys)
        for (piece, slab) in slabs where !shown.contains(piece) {
            slab.root.removeFromParent()
            pieces[ObjectIdentifier(slab.root)] = nil
            slabs[piece] = nil
        }
        for item in items {
            guard let pose = poses[item.piece] else { continue }
            let slab = slabs[item.piece] ?? make(item)
            slab.move(to: pose, animates: animates && !isFirst)
            slab.show(item.face, item.finish, spine: item.title)
            slab.describe(item.title, value: item.value)
        }
    }

    private func make(_ item: Item) -> Slab {
        let isSheet = if case .work = item.piece { true } else { false }
        let slab =
            isSheet
            ? Slab(item.title, size: Shelf.sheet, corner: 0.007)
            : Slab(item.title, size: Shelf.slab, corner: 0.01)
        slab.start(from: item.origin.flatMap { slabs[$0] })
        root.addChild(slab.root)
        slabs[item.piece] = slab
        pieces[ObjectIdentifier(slab.root)] = item.piece
        return slab
    }

    /// A tap can land on any part of a slab.
    func activate(_ entity: Entity) {
        var next: Entity? = entity
        while let current = next {
            if let piece = pieces[ObjectIdentifier(current)] { return onActivate?(piece) ?? () }
            next = current.parent
        }
    }

    private static func step(_ step: (height: Float, depth: Float, length: Float)) -> Entity {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: UIColor(white: 0.55, alpha: 1))
        material.roughness = 0.5
        material.blending = .transparent(opacity: 0.35)
        let entity = ModelEntity(
            mesh: .generateBox(
                width: Shelf.width, height: step.height, depth: step.length, cornerRadius: 0.006),
            materials: [material])
        entity.position = [0, Shelf.floor + step.height / 2, step.depth]
        return entity
    }
}
