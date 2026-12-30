import SwiftUI
import UniformTypeIdentifiers

/// Where the cards are for a width: as many beside each other as stay as wide as a name
/// needs, and at least two. The last row fills the width too.
struct PinPlaces: Equatable {
    private(set) var frames: [CGRect] = []
    private(set) var height = 0.0

    /// - Parameters:
    ///   - scale: how large the person has their text.
    ///   - isSingle: a card a row, for the largest text.
    init(_ count: Int, width: Double, scale: Double = 1, isSingle: Bool = false) {
        guard count > 0, width > 0, width.isFinite else { return }
        let gap = width >= 368 ? 10.0 : 8.0
        let columns = isSingle ? 1 : max(2, Int((width + gap) / (260 + gap)))
        let usual = width >= 368 ? 104.0 : width >= 300 ? 100 : width >= 270 ? 88 : 84
        // However large the text, a card stays wider than it's high.
        let side = min(usual * scale, isSingle ? width * 0.62 : (width - gap) / 2 * 0.68)
        let rows = (count + columns - 1) / columns
        for row in 0..<rows {
            // Rows differ by one card at most, with the fuller ones first.
            let cards = count / rows + (row < count % rows ? 1 : 0)
            let one = (width - Double(cards - 1) * gap) / Double(cards)
            for card in 0..<cards {
                frames.append(
                    CGRect(
                        x: Double(card) * (one + gap), y: Double(row) * (side + gap), width: one,
                        height: side))
            }
        }
        height = Double(rows) * (side + gap) - gap
    }

    /// The card's place that's there, or closest to it.
    func index(at point: CGPoint) -> Int? {
        frames.indices.min { distance(from: point, to: frames[$0]) < distance(from: point, to: frames[$1]) }
    }

    private func distance(from point: CGPoint, to frame: CGRect) -> Double {
        hypot(
            max(frame.minX - point.x, 0, point.x - frame.maxX),
            max(frame.minY - point.y, 0, point.y - frame.maxY))
    }
}

extension PinOrder {
    /// The cards as they are with one held over that place, whether it was one of them or not.
    static func shown(
        _ id: String, at place: CGPoint, among pinned: [String], places: (Int) -> PinPlaces
    ) -> [String]? {
        var order = pinned.filter { $0 != id }
        guard let index = places(order.count + 1).index(at: place) else { return nil }
        order.insert(id, at: min(index, order.count))
        return order
    }
}

private struct PinLayout: Layout {
    let scale: Double
    let isSingle: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 360, height: 0)).width
        return CGSize(width: width, height: places(subviews.count, width).height)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        for (card, frame) in zip(subviews, places(subviews.count, bounds.width).frames) {
            card.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    func places(_ count: Int, _ width: Double) -> PinPlaces {
        PinPlaces(count, width: width, scale: scale, isSingle: isSingle)
    }
}

/// The coordinator that's being dragged, from the grid or from the list below it.
@MainActor
@Observable
final class PinDrag {
    @ObservationIgnored fileprivate(set) var id: String?
    /// The cards as they'd be if it were let go now.
    fileprivate(set) var order: [String]?

    func move(to place: CGPoint, among pinned: [String], places: (Int) -> PinPlaces) {
        guard let id, let next = PinOrder.shown(id, at: place, among: pinned, places: places) else { return }
        if next != order { order = next }
    }

    func leave() { order = nil }

    /// Ends it.
    /// - Returns: what to save: the cards as they're shown, unless it was let go elsewhere.
    func drop() -> (id: String, order: [String])? {
        defer { (id, order) = (nil, nil) }
        guard let id, let order else { return nil }
        return (id, order)
    }

    func begin(_ id: String) -> NSItemProvider {
        self.id = id
        let provider = NSItemProvider()
        provider.registerDataRepresentation(for: .pinnedCoordinator, visibility: .ownProcess) {
            $0(Data(id.utf8), nil)
            return nil
        }
        return provider
    }
}

extension UTType {
    /// A coordinator on its way to another place, only within the app.
    static let pinnedCoordinator = UTType(exportedAs: "app.getbb.coordinator")
}

extension EnvironmentValues {
    /// There where coordinators can be pinned by dragging them up.
    @Entry var pinDrag: PinDrag?
}

/// A coordinator's row can be dragged to the cards, if there are any.
struct PinDraggable: ViewModifier {
    @Environment(\.pinDrag) private var drag
    let id: String?

    func body(content: Content) -> some View {
        if let drag, let id { content.onDrag { drag.begin(id) } } else { content }
    }
}

/// The pinned coordinators as cards, in the person's order.
struct PinGrid: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.cardSpace) private var cardSpace
    @Environment(\.editMode) private var editMode
    @Environment(\.threadHand) private var hand
    @Environment(\.threadLinks) private var links
    @Environment(\.threadOrder) private var order
    @Environment(\.threadsAhead) private var ahead
    @Environment(\.threadsPlace) private var threadsPlace
    @Environment(\.openURL) private var openURL
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var scale = 1.0
    let families: [ThreadFamily]
    /// All coordinators, for one that comes up from the list.
    let all: [ThreadFamily]
    /// The one that's open beside the list. The grid asks itself, for the list to stay as it is
    /// when that's another.
    let opened: () -> String?
    let drag: PinDrag

    var body: some View {
        // Selecting several goes through the rows.
        let isPicking = editMode?.wrappedValue.isEditing ?? false
        let layout = PinLayout(scale: scale, isSingle: typeSize.isAccessibilitySize)
        OwnHost(carried: isPicking ? nil : carried(in: layout)) { place, size in
            isPicking ? nil : held(at: place, in: layout.places(families.count, size.width))
        } content: {
            PinCards(
                families: families, all: all, opened: opened(), drag: drag, layout: layout, moves: moves
            )
            .disabled(isPicking)
            .opacity(isPicking ? 0.4 : 1)
            .environment(model)
            .environment(places)
            .environment(\.cardSpace, cardSpace)
            .environment(\.threadHand, hand)
            .environment(\.threadLinks, links)
            .environment(\.threadsAhead, ahead)
            .environment(\.threadsPlace, threadsPlace)
        }
    }

    // MARK: - Dropping one

    /// What was let go here is saved as it's shown, whatever a busy app hears of it, or how late.
    private func carried(in layout: PinLayout) -> Carried? {
        #if os(visionOS)
            nil
        #else
            Carried(type: .pinnedCoordinator) { place, size in
                withAnimation(.unlessStill(.snappy)) {
                    drag.move(to: place, among: families.map(\.id)) { layout.places($0, size.width) }
                }
            } leave: {
                withAnimation(.unlessStill(.snappy)) { drag.leave() }
            } drop: {
                guard let (id, order) = drag.drop() else { return }
                model.board.pin(id, in: order)
            }
        #endif
    }

    // MARK: - Holding one

    private func held(at place: CGPoint, in places: PinPlaces) -> HeldPart? {
        guard let hand, let links, let index = places.frames.firstIndex(where: { $0.contains(place) }),
            families.indices.contains(index)
        else { return nil }
        let family = families[index]
        let thread = family.thread
        var menu: [MenuPart] = [.section(moves(thread.id).map(MenuPart.deed))]
        if !family.members.isEmpty {
            menu.append(
                .menu(
                    title: Word.workers(family.count), symbol: AppTab.work.symbol,
                    family.members.map { member in
                        .deed(Deed(title: member.thread.title) { links.open(member.thread) })
                    }))
        }
        let exits = ThreadExits(
            link: links.link(thread), openURL: { openURL($0) },
            openInWindow: supportsMultipleWindows ? { links.openInWindow(thread) } : nil)
        menu += hand.menu(for: family, exits, select: nil) { order.next(after: family.id) }
        return HeldPart(outline: CardOutline().path(in: places.frames[index]), menu: menu)
    }

    /// To move it without dragging.
    private func moves(_ id: String) -> [Deed] {
        let ids = families.map(\.id)
        let isSingle = typeSize.isAccessibilitySize
        guard let place = ids.firstIndex(of: id) else { return [] }
        func move(to place: Int) {
            var order = ids.filter { $0 != id }
            order.insert(id, at: min(place, order.count))
            withAnimation(.unlessStill(.snappy)) { model.board.pin(id, in: order) }
            guard let place = order.firstIndex(of: id) else { return }
            AccessibilityNotification.Announcement("\(place + 1) of \(order.count)").post()
        }
        var moves: [Deed] = []
        if place > 0 {
            moves.append(
                Deed(
                    title: isSingle ? "Move up" : "Move left",
                    symbol: isSingle ? "arrow.up" : "arrow.left"
                ) { move(to: place - 1) })
        }
        if place < ids.count - 1 {
            moves.append(
                Deed(
                    title: isSingle ? "Move down" : "Move right",
                    symbol: isSingle ? "arrow.down" : "arrow.right"
                ) { move(to: place + 1) })
        }
        return moves
    }
}

private struct PinCards: View {
    @Environment(AppModel.self) private var model
    #if os(visionOS)
        @State private var width = 0.0
    #endif

    let families: [ThreadFamily]
    let all: [ThreadFamily]
    let opened: String?
    let drag: PinDrag
    let layout: PinLayout
    let moves: (String) -> [Deed]

    var body: some View {
        let shown = shown
        layout {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, family in
                PinButtonCard(
                    family: family, isSelected: opened == family.id, drag: drag,
                    place: "\(index + 1) of \(shown.count)", moves: moves)
            }
        }
        // Between two cards it's over them as well.
        .contentShape(.rect)
        #if os(visionOS)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .onDrop(
                of: [.pinnedCoordinator],
                delegate: PinDrop(
                    drag: drag, board: model.board, pinned: families.map(\.id),
                    places: { layout.places($0, width) }))
        #endif
    }

    private var shown: [ThreadFamily] {
        guard let order = drag.order else { return families }
        return order.compactMap { id in all.first { $0.id == id } }
    }
}

#if os(visionOS)
    private struct PinDrop: DropDelegate {
        let drag: PinDrag
        let board: ThreadBoard
        let pinned: [String]
        let places: (Int) -> PinPlaces

        func validateDrop(info: DropInfo) -> Bool {
            drag.id != nil && info.hasItemsConforming(to: [.pinnedCoordinator])
        }

        func dropEntered(info: DropInfo) { move(to: info.location) }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            move(to: info.location)
            return DropProposal(operation: .move)
        }

        func dropExited(info: DropInfo) {
            withAnimation(.unlessStill(.snappy)) { drag.order = nil }
        }

        func performDrop(info: DropInfo) -> Bool {
            guard let id = drag.id, let order = drag.order else { return false }
            board.pin(id, in: order)
            drag.order = nil
            drag.id = nil
            return true
        }

        private func move(to place: CGPoint) {
            guard let id = drag.id,
                let order = PinOrder.shown(id, at: place, among: pinned, places: places)
            else { return }
            if order != drag.order { withAnimation(.unlessStill(.snappy)) { drag.order = order } }
        }
    }
#endif

/// A card to open and drag. Its menu is the grid's.
private struct PinButtonCard: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.cardSpace) private var cardSpace
    @State private var height = 0.0
    @Environment(\.threadHand) private var hand
    @Environment(\.threadLinks) private var links
    let family: ThreadFamily
    let isSelected: Bool
    let drag: PinDrag
    /// Where it is among the cards.
    let place: String
    let moves: (String) -> [Deed]

    private var thread: ThreadSummary { family.thread }

    var body: some View {
        let board = model.board
        let entries = board.desk.attention?.entries ?? []
        let hasNews = board.decisions?.hasNews(thread, at: board.time) ?? false
        let mine = entries.filter { $0.belongs(to: thread.id) }.sorted(by: Attention.Entry.comesBefore)
        let sign = PinFace.Sign(mine, hasNews: hasNews)
        let water = board.water(of: [thread.id])
        let cover = board.cover(of: thread)
        Button {
            open()
        } label: {
            PinCard(
                face: PinFace(
                    name: thread.title.withoutCoordinator, hue: cover.hue,
                    texture: board.texture(of: thread.id), outline: Outline(threadID: thread.id),
                    picture: cover.own.first?.hash, water: water, sign: sign, isWorking: family.isWorking),
                isSelected: isSelected)
        }
        .buttonStyle(PinButtonStyle())
        .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        .growsToThread(
            thread.id, isOpen: places.card == thread.id, in: cardSpace, corner: CardOutline.corner(height))
        .contentShape(CardOutline())
        .contentShape([.dragPreview, .hoverEffect], CardOutline())
        #if os(visionOS)
            .hoverEffect(.highlight)
        #endif
        .onDrag { drag.begin(thread.id) }
        .readiesThread(thread.id)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel(thread.title)
        .accessibilityValue(
            [
                board.told(
                    board.decisions?.coordinators[thread.id]?.spoken(
                        sign: mine.first?.kind, hasNews: hasNews, isWorking: family.isWorking,
                        project: thread.projectName, water: water?.spoken) ?? ""), place,
            ].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityIdentifier("pinned")
        .accessibilityAction { open() }
        .accessibilityActions {
            ForEach(moves(thread.id)) { DeedButton(deed: $0) }
            if let hand { DeedButton(deed: hand.pin(family)) }
        }
        // SwiftUI takes the place it had before the cards moved.
        .accessibilityActivationPoint(.center)
    }

    private func open() {
        links?.open(thread)
        places.noteCard(thread.id)
    }
}

private struct PinButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        // What's drawn on a card may reach beyond it.
        configuration.label.allowsHitTesting(false).contentShape(CardOutline())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
