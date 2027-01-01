import SwiftUI

/// A strip of cards that goes on beyond its window, left and right of it. It's the strip in the
/// window that scrolls, and the cards outside follow.
@MainActor
@Observable
final class RoomStrip: Identifiable {
    struct Card: Identifiable {
        let id: AnyHashable
        let start, width: Double
        let look: () -> AnyView
    }

    /// Where it is in its window, all zero if it isn't to be seen.
    struct Sight: Equatable {
        var top = 0.0, height = 0.0
        /// From the window's left edge to where it begins. It may go on below a list there.
        var start = 0.0
        var window = 0.0
        /// How much of it there is beside the window, up to 1. It goes as it scrolls under a bar.
        var opacity = 0.0
        /// The sides where nothing is between it and the window's edge.
        var edges: Edge.Set = []
    }

    var cards: [Card] = [] { didSet { look() } }
    /// What the cards find around them in the window.
    fileprivate(set) var environment = EnvironmentValues()
    var sight = Sight() { didSet { look() } }
    /// What of it is to be seen in the window, from where it begins: not what's below a list or the
    /// details.
    var clear = -Double.infinity...Double.infinity
    /// How far it's scrolled: what's where it begins.
    var offset = 0.0 { didSet { look() } }
    /// The sides where there are cards beside the window.
    private(set) var outside: Edge.Set = []
    /// For who keeps an eye on where it is.
    @ObservationIgnored var onPull: (_ isAtEnd: Bool) -> Void = { _ in }
    @ObservationIgnored fileprivate weak var scroll: UIScrollView?
    @ObservationIgnored private var held: Double?

    private func look() {
        var sides = sight.edges
        if cards.first.map({ beyond($0, .leading).upperBound > 1 }) != true { sides.remove(.leading) }
        if cards.last.map({ beyond($0, .trailing).upperBound > 1 }) != true { sides.remove(.trailing) }
        // It changes seldom, and where the strip is with every frame.
        if sides != outside { outside = sides }
    }

    // MARK: - Where a card is

    /// From the window's edge to the card's, outwards. Less than 0 is within the window.
    func beyond(_ card: Card, _ edge: HorizontalEdge) -> ClosedRange<Double> {
        let left = sight.start + card.start - offset
        let near = edge == .trailing ? left - sight.window : -left - card.width
        return near...near + card.width
    }

    /// Outside, a card has no box. So the one in the window gets flat on its way out, for the two
    /// parts to fit in the window's edge. Where a list or the details begin, it has none any more:
    /// it would be over them.
    func depth(of id: AnyHashable) -> Double {
        guard let card = cards.first(where: { $0.id == id }) else { return 1 }
        let left = card.start - offset
        let within = min(
            sight.edges.contains(.leading) ? .infinity : left - clear.lowerBound,
            sight.edges.contains(.trailing) ? .infinity : clear.upperBound - left - card.width)
        guard within > 0 else { return 0 }
        let crossed = [(HorizontalEdge.leading, Edge.Set.leading), (.trailing, .trailing)].map { edge, side in
            guard sight.edges.contains(side) else { return 0.0 }
            let place = beyond(card, edge)
            return max(0, min(-place.lowerBound, place.upperBound))
        }
        return min(max(Self.flat, 1 - (crossed.max() ?? 0) / 40), max(Self.flat, within / 16))
    }
    private static let flat = 0.02

    /// Gone before the strip ends, so that it has no edge in the room.
    static func opacity(at middle: Double) -> Double {
        let gone = min(1, max(0, (middle - 240) / 320))
        return 1 - gone * gone * (3 - 2 * gone)
    }

    // MARK: - Pulled at from outside

    private var limits: ClosedRange<Double> {
        guard let scroll else { return 0...0 }
        let first = -scroll.adjustedContentInset.left
        return first...max(first, scroll.contentSize.width + scroll.adjustedContentInset.right - scroll.bounds.width)
    }

    func pull(by distance: Double) {
        guard let scroll else { return }
        let from = held ?? scroll.contentOffset.x
        held = from
        scroll.contentOffset.x = min(limits.upperBound, max(limits.lowerBound, from - distance))
    }

    /// - Parameter distance: how far it would go on by itself.
    func letGo(after distance: Double) {
        guard let scroll, let from = held else { return }
        held = nil
        let end = Self.rest(near: from - distance, in: limits, of: cards)
        onPull(end >= limits.upperBound - 1)
        scroll.setContentOffset(CGPoint(x: end, y: scroll.contentOffset.y), animated: true)
    }

    /// With a card where the first one begins, or at the end.
    static func rest(near target: Double, in limits: ClosedRange<Double>, of cards: [Card]) -> Double {
        let places = cards.map { limits.lowerBound + $0.start }.filter(limits.contains) + [limits.upperBound]
        return places.min { abs($0 - target) < abs($1 - target) } ?? target
    }
}

/// The strips in a window that may go on beyond it.
@MainActor
@Observable
final class RoomStrips {
    /// The window's sides that have room beside them.
    fileprivate(set) var edges: Edge.Set = []
    private(set) var all: [RoomStrip] = []

    func add(_ strip: RoomStrip) { if !all.contains(where: { $0 === strip }) { all.append(strip) } }
    func remove(_ strip: RoomStrip) { all.removeAll { $0 === strip } }
}

extension EnvironmentValues {
    /// Those of the window; nil where none may go beyond it.
    @Entry fileprivate var roomStrips: RoomStrips?
}

/// The app's windows that are open. A thread's opens on the right of the main one, and what would
/// reach from the one into the other makes the system fade one of them.
@MainActor
@Observable
final class RoomNeighbours {
    enum Kind { case main, beside }

    static let shared = RoomNeighbours()
    private var open: [UUID: Kind] = [:]

    func note(_ id: UUID, _ kind: Kind?) { if open[id] != kind { open[id] = kind } }

    /// The sides of such a window where nothing of the app stands. On the main one's left
    /// there are the tabs.
    func free(for kind: Kind) -> Edge.Set {
        switch kind {
        case .main: open.values.contains(.beside) ? [] : .trailing
        case .beside: open.values.contains(.main) ? .trailing : .horizontal
        }
    }
}

// MARK: - In the window

extension View {
    /// Lets this strip go on in the room, where it gets to the window's edge.
    func goesIntoRoom(_ strip: RoomStrip) -> some View { modifier(GoesIntoRoom(strip: strip)) }

    /// A card of it, in the window.
    func inRoomStrip(_ strip: RoomStrip, _ id: AnyHashable) -> some View {
        modifier(FlatInEdge(strip: strip, id: id))
    }

    /// Has the window's strips go on in the room, on the sides where nothing else stands.
    func strewsStrips(as kind: RoomNeighbours.Kind) -> some View { modifier(StrewsStrips(kind: kind)) }
}

private struct GoesIntoRoom: ViewModifier {
    @Environment(\.roomStrips) private var strips
    @Environment(\.windowSize) private var window
    /// None for a thread that waits unseen behind the one that shows.
    @Environment(\.boxDepth) private var depth
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let strip: RoomStrip

    func body(content: Content) -> some View {
        let edges = reducesMotion || depth == 0 || window == .zero ? [] : strips?.edges ?? []
        content
            .onScrollGeometryChange(for: Double.self) { $0.visibleRect.minX } action: { strip.offset = $1 }
            .onGeometryChange(for: RoomStrip.Sight.self) { [window] proxy in
                guard !edges.isEmpty else { return .init() }
                let own = CGRect(origin: .zero, size: proxy.size)
                let seen = proxy.bounds(of: .scrollView(axis: .vertical))?.intersection(own) ?? own
                let opacity = min(1, (seen.height / max(1, own.height) - 0.3) / 0.5)
                guard !seen.isEmpty, opacity > 0 else { return .init() }
                let frame = proxy.frame(in: .global)
                var free = edges
                if frame.minX > 1 { free.remove(.leading) }
                if frame.maxX < window.width - 1 { free.remove(.trailing) }
                return free.isEmpty
                    ? .init()
                    : .init(
                        top: frame.minY, height: frame.height, start: frame.minX - proxy.safeAreaInsets.leading,
                        window: window.width, opacity: opacity, edges: free)
            } action: {
                strip.sight = $0
            }
            .onGeometryChange(for: ClosedRange<Double>.self) { proxy in
                let start = proxy.safeAreaInsets.leading
                return start...start + proxy.size.width
            } action: {
                strip.clear = $0
            }
            .onAppear { strips?.add(strip) }
            .onDisappear { strips?.remove(strip) }
    }
}

private struct FlatInEdge: ViewModifier {
    let strip: RoomStrip
    let id: AnyHashable

    func body(content: Content) -> some View { content.environment(\.boxShare, strip.depth(of: id)) }
}

/// Goes behind a strip's cards, to know what they have around them and what scrolls them.
struct RoomStripReader: UIViewRepresentable {
    let strip: RoomStrip
    let cards: [RoomStrip.Card]

    final class Finder: UIView {
        weak var strip: RoomStrip?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var next = superview
            while let view = next, !(view is UIScrollView) { next = view.superview }
            strip?.scroll = next as? UIScrollView
        }
    }

    func makeUIView(context: Context) -> Finder {
        let view = Finder()
        view.isUserInteractionEnabled = false
        view.strip = strip
        return view
    }

    func updateUIView(_: Finder, context: Context) {
        let environment = context.environment
        // Not while SwiftUI is at work on what shows them.
        Task {
            strip.cards = cards
            strip.environment = environment
        }
    }
}

// MARK: - Beside the window

private struct StrewsStrips: ViewModifier {
    @Environment(\.windowSize) private var window
    @Environment(\.scenePhase) private var phase
    let kind: RoomNeighbours.Kind
    @State private var strips = RoomStrips()
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .environment(\.roomStrips, strips)
            // Even a hidden one would take the room, and the system fades what stands there.
            .background {
                if isOut(.trailing) {
                    Color.clear.ornament(attachmentAnchor: .scene(.trailing), contentAlignment: .leading) { wing(.trailing) }
                }
                if isOut(.leading) {
                    Color.clear.ornament(attachmentAnchor: .scene(.leading), contentAlignment: .trailing) { wing(.leading) }
                }
            }
            .onChange(of: RoomNeighbours.shared.free(for: kind), initial: true) { strips.edges = $1 }
            .onChange(of: phase, initial: true) { RoomNeighbours.shared.note(id, $1 == .background ? nil : kind) }
            .onDisappear { RoomNeighbours.shared.note(id, nil) }
    }

    private func isOut(_ edge: Edge.Set) -> Bool { strips.all.contains { $0.outside.contains(edge) } }

    /// As high as the window, for the strips to keep to those in it as they go up and down.
    private func wing(_ edge: HorizontalEdge) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(strips.all) { Wing(strip: $0, edge: edge) }
        }
        .frame(width: Wing.reach, height: max(1, window.height), alignment: .topLeading)
        .frame(width: Wing.room, alignment: edge == .leading ? .trailing : .leading)
        .accessibilityHidden(true)
    }
}

/// What of a strip is beyond one edge of the window, turned towards the person as the side of a
/// wide screen.
private struct Wing: View {
    static let reach = 800.0
    private static let angle = 38.0
    /// What it takes of the room, as it's turned and its end can't be seen.
    static let room = 480.0
    let strip: RoomStrip
    let edge: HorizontalEdge

    private var isOut: Bool { strip.outside.contains(edge == .leading ? .leading : .trailing) }

    var body: some View {
        ZStack {
            if isOut {
                cards
                    .environment(\.self, strip.environment)
                    .opacity(strip.sight.opacity)
                    .offset(y: strip.sight.top)
                    .transition(.opacity)
            }
        }
        .animation(.place, value: isOut)
    }

    private var cards: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(strip.cards.filter(isNear)) { WingCard(strip: strip, card: $0, edge: edge) }
        }
        .frame(width: Self.reach, height: strip.sight.height)
        .clipped()
        .highPriorityGesture(
            DragGesture(minimumDistance: 12)
                .onChanged { strip.pull(by: $0.translation.width) }
                .onEnded { strip.letGo(after: $0.predictedEndTranslation.width) }
        )
        .rotation3DEffect(
            .degrees(edge == .leading ? Self.angle : -Self.angle), axis: (x: 0, y: 1, z: 0),
            anchor: edge == .leading ? .trailing : .leading)
    }

    /// Made a little before it comes out of the window.
    private func isNear(_ card: RoomStrip.Card) -> Bool {
        let place = strip.beyond(card, edge)
        return place.upperBound > -300 && RoomStrip.opacity(at: (place.lowerBound + place.upperBound) / 2) > 0
    }
}

private struct WingCard: View {
    let strip: RoomStrip
    let card: RoomStrip.Card
    let edge: HorizontalEdge

    var body: some View {
        let place = strip.beyond(card, edge)
        Look(card: card)
            // For a box, the system takes room that it doesn't give back, and fades what stands there.
            .environment(\.boxDepth, 0)
            .frame(width: card.width, height: strip.sight.height)
            .opacity(RoomStrip.opacity(at: (place.lowerBound + place.upperBound) / 2))
            .offset(x: edge == .leading ? Wing.reach - place.upperBound : place.lowerBound)
    }

    /// Stays as it is while the strip moves.
    private struct Look: View {
        let card: RoomStrip.Card

        var body: some View {
            card.look()
                // In the window there's its glass behind a card.
                .background { GalleryCard.shape.fill(Color(white: 0.17)) }
        }
    }
}
