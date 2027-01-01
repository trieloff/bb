import SwiftUI

/// Cards of one height side by side. A single one stands in the text's column;
/// several go from edge to edge of the window, the first one where the text begins.
struct GalleryStrip<Item: Identifiable, Card: View>: View where Item.ID: Hashable & Sendable {
    @Environment(\.threadColumn) private var column
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.groupsForVoiceOver) private var hasVoiceOver
    let items: [Item]
    let alignment: HorizontalAlignment
    /// Whether to begin at the end, and go along with what's added there.
    let isLive: Bool
    /// Whether VoiceOver has it as one thing. Each card has to say what it is with `speaks`, and
    /// what's in it is out of reach otherwise, so not where one chooses among them.
    let isOneStop: Bool
    let width: (Item) -> Double
    @ViewBuilder let card: (Item) -> Card
    /// Whether the person left it at its end.
    @State private var isAtEnd = true
    @State private var phase = ScrollPhase.idle
    @State private var following = Following()
    /// The cards that showed, or nearly.
    @State private var made: Set<Item.ID> = []

    /// The one VoiceOver is at; nil for where the strip begins.
    @State private var heard: Item.ID?

    /// As it was when the strip came; what it's about may change while it's in view.
    @State private var beganAtEnd: Bool
    #if os(visionOS)
        /// The same strip beyond the window's edges.
        @State private var beyond = RoomStrip()
    #endif

    init(
        items: [Item], alignment: HorizontalAlignment = .leading, isLive: Bool = false, beginsAtEnd: Bool = false,
        isOneStop: Bool = false,
        width: @escaping (Item) -> Double, @ViewBuilder card: @escaping (Item) -> Card
    ) {
        (self.items, self.alignment, self.isLive, self.isOneStop) = (items, alignment, isLive, isOneStop)
        (self.width, self.card) = (width, card)
        _beganAtEnd = State(initialValue: isLive || beginsAtEnd)
    }

    private var groups: Bool { isOneStop && hasVoiceOver }
    private var staysAtEnd: Bool { isLive || beganAtEnd || alignment == .trailing }

    var body: some View {
        cards
            .isSilent(groups)
            .overlayPreferenceValue(SpokenCards.self) { spoken in if groups { stop(spoken) } }
            // It's no card of something around it.
            .transformPreference(SpokenCards.self) { $0 = [] }
    }

    /// All of it as one thing to go to, which is the card in front. A swipe up or down goes on
    /// to the next.
    @ViewBuilder
    private func stop(_ spoken: [SpokenCards.Named]) -> some View {
        let index = items.firstIndex { $0.id == heard } ?? (staysAtEnd ? items.count - 1 : 0)
        if items.indices.contains(index) {
            let id = AnyHashable(items[index].id)
            SpokenStop(
                card: spoken.first { $0.id == id }?.card ?? SpokenCard(label: "Loading", traits: []),
                place: SpokenPlace(index: index, count: items.count) { steps in
                    let next = index + steps
                    // Those beside it are to be there by the time they're asked for.
                    made.formUnion(items[max(0, next - 2)...min(items.count - 1, next + 2)].map(\.id))
                    isAtEnd = next == items.count - 1
                    heard = items[next].id
                })
        }
    }

    @ViewBuilder
    private var cards: some View {
        if items.count == 1, let item = items.first {
            card(item).speaks(as: item.id).frame(maxWidth: .infinity, alignment: .init(horizontal: alignment, vertical: .center))
        } else if alignment == .trailing {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: GalleryCard.gap) { ForEach(items) { card($0).speaks(as: $0.id) } }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                strip
            }
        } else {
            strip
        }
    }

    /// Whether it's one of those that show first.
    private func isSoon(_ item: Item) -> Bool {
        (staysAtEnd ? items.suffix(4) : items.prefix(4)).contains { $0.id == item.id }
    }

    /// How far beside what's in view cards are made. A strip in a Mac's window is wide, and
    /// each card takes a part of a frame.
    private static var beside: Double {
        #if targetEnvironment(macCatalyst)
            350
        #else
            .infinity
        #endif
    }

    /// Those in view and up to a strip's width beside it. The strip looks for all of them, as
    /// every card would do that anew with each step of the messages' scroll.
    private func near(_ seen: CGRect) -> [Item.ID] {
        let beside = min(seen.width, Self.beside)
        var start = 0.0
        return items.compactMap { item in
            let left = start
            let right = left + width(item)
            start = right + GalleryCard.gap
            return right > seen.minX - beside && left < seen.maxX + beside ? item.id : nil
        }
    }

    private struct Extent: Equatable {
        let content, room: Double
        let margins: EdgeInsets
        let count: Int
        let isAtEnd: Bool

        init(_ geometry: ScrollGeometry, count: Int) {
            (content, room) = (geometry.contentSize.width, geometry.containerSize.width)
            (margins, self.count) = (geometry.contentInsets, count)
            // It may also stand beyond its end, as the room changes.
            let end = max(content + margins.trailing, room - margins.leading)
            isAtEnd = abs(geometry.visibleRect.maxX - end) <= 1
        }

        func isSized(as other: Extent) -> Bool {
            content == other.content && room == other.room && margins == other.margins && count == other.count
        }
    }

    /// Every card has its place from the start. A `LazyHStack` guesses at the widths of
    /// those it hasn't made, and to scroll to its end while another one comes, SwiftUI
    /// went to and fro between a guess and the real end without ever drawing again.
    private var strip: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: GalleryCard.gap) {
                    ForEach(items) { item in
                        Room(width: width(item)) {
                            if made.contains(item.id) || isSoon(item) || hasVoiceOver && !isOneStop { card(item).speaks(as: item.id) }
                        }
                        #if os(visionOS)
                            .inRoomStrip(beyond, item.id)
                        #endif
                    }
                }
                .scrollTargetLayout()
                #if os(visionOS)
                    .background { RoomStripReader(strip: beyond, cards: cardsBeyond) }
                #endif
            }
            #if os(visionOS)
                .goesIntoRoom(beyond)
            #endif
            .scrollTargetBehavior(.viewAligned)
            .onScrollGeometryChange(for: [Item.ID].self) { near($0.visibleRect) } action: { _, near in
                made.formUnion(near)
            }
            .onChange(of: heard) { _, id in if let id { reader.scrollTo(id, anchor: .center) } }
            .scrollIndicators(.hidden)
            .contentMargins(.leading, column.lead, for: .scrollContent)
            .contentMargins(.trailing, column.trail, for: .scrollContent)
            .defaultScrollAnchor(staysAtEnd ? .trailing : .leading, for: .initialOffset)
            .onScrollPhaseChange { old, new, context in
                phase = new
                if new == .tracking || new == .interacting { following.end() }
                // What moves it otherwise isn't the person.
                guard new == .idle, old != .animating else { return }
                let geometry = context.geometry
                isAtEnd =
                    geometry.visibleRect.maxX >= geometry.contentSize.width + geometry.contentInsets.trailing - 40
            }
            // It grows with new cards, and the text's column finds its place as the thread
            // opens.
            .onScrollGeometryChange(for: Extent.self) {
                Extent($0, count: items.count)
            } action: { old, new in
                following.note(isThere: new.isAtEnd)
                if staysAtEnd, !new.isSized(as: old) { following.begin { goToEnd(reader) } }
                guard !new.isAtEnd, following.isUnderWay else { return }
                goToEnd(reader, isAnimated: new.count > old.count && !reducesMotion)
            }
            .onAppear {
                if staysAtEnd { following.begin { goToEnd(reader) } }
                #if os(visionOS)
                    // Not the strip itself, which has this.
                    beyond.onPull = { [following, atEnd = $isAtEnd] in
                        following.end()
                        atEnd.wrappedValue = $0
                    }
                #endif
            }
        }
        .padding(.leading, -column.lead)
        .padding(.trailing, -column.trail)
    }

    #if os(visionOS)
        private var cardsBeyond: [RoomStrip.Card] {
            var start = 0.0
            // With the strip itself in them, it would stay for good: it has the cards.
            return items.map { [card] item in
                let own = width(item)
                defer { start += own + GalleryCard.gap }
                return .init(id: item.id, start: start, width: own) { AnyView(card(item)) }
            }
        }
    #endif

    /// Unless the person has it, or left it elsewhere.
    private func goToEnd(_ reader: ScrollViewProxy, isAnimated: Bool = false) {
        guard staysAtEnd, isAtEnd, phase == .idle || phase == .animating, let last = items.last else { return }
        withAnimation(isAnimated ? .large : nil) { reader.scrollTo(last.id, anchor: .trailing) }
    }
}

/// Goes along with a strip's end, from when the strip or what's in it takes another size until
/// it has stood at its end for a while. It may take its place some steps later. At any other time
/// it's someone who pulls at it, which moves it before its phase says so.
///
/// It counts looks and not the time, which goes on while the app is held up.
@MainActor
private final class Following {
    private(set) var isUnderWay = false
    private var isThere = true
    /// Looks since it last moved.
    private var still = 0
    private var looking: Task<Void, Never>?

    func note(isThere: Bool) {
        self.isThere = isThere
        still = 0
    }

    func begin(_ goToEnd: @escaping () -> Void) {
        isUnderWay = true
        still = 0
        looking?.cancel()
        looking = Task { [weak self] in
            var tries = 0
            while true {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, let self else { return }
                still += 1
                if isThere {
                    if still >= 10 { return end() }
                } else if still >= 7 {
                    // It was asked to go there, and didn't.
                    guard tries < 10 else { return }
                    tries += 1
                    still = 0
                    goToEnd()
                }
            }
        }
    }

    func end() {
        isUnderWay = false
        looking?.cancel()
    }
}

enum GalleryCard {
    static let gap = 10.0
    static let corner = 14.0
    /// Between its edge and its words.
    static let margin = 14.0
    static var shape: RoundedRectangle { .init(cornerRadius: corner, style: .continuous) }
}

/// Where something of a conversation is, as seen by the person.
enum Nearness {
    case far, above, near

    /// A screen ahead counts as near, for it to be ready by the time it's there.
    init(_ proxy: GeometryProxy) {
        guard let seen = proxy.bounds(of: .scrollView(axis: .vertical)) else {
            self = .near
            return
        }
        let own = CGRect(origin: .zero, size: proxy.size)
        if own.maxY <= seen.minY - seen.height || own.minY >= seen.maxY + seen.height {
            self = .far
        } else {
            self = own.maxY < seen.minY ? .above : .near
        }
    }
}

/// Leaves the room for something high, and only makes it once the person comes near.
/// A long thread has a lot of strips, and most are never looked at. An entry that stands apart
/// has it made ahead with all the rest, unless that's only to learn how high it is.
struct NearGate<Content: View>: View {
    @Environment(\.isApart) private var isApart
    @Environment(\.rowPlace) private var row
    let height: Double
    @Binding var place: Nearness
    @ViewBuilder let content: Content
    @State private var isMade = false

    var body: some View {
        ZStack {
            if isMade || isApart && row?.isWhole != false { content } else { Color.clear }
        }
        .frame(height: height)
        .tellsNearness { place in
            self.place = place
            if place != .far { isMade = true }
        }
    }
}

extension ThreadColumn {
    /// The one for something that stands further in.
    func inset(by leading: Double) -> ThreadColumn {
        var column = self
        column.width = max(0, width - leading)
        column.lead += leading
        column.hangsMarks = false
        return column
    }

    /// The one in something with edges of its own.
    func enclosed(by sides: Double) -> ThreadColumn {
        var column = self
        (column.width, column.lead, column.trail) = (max(0, width - sides), 0, 0)
        column.hangsMarks = false
        return column
    }
}

/// Moves its content in, and lets what goes from edge to edge know.
private struct InsetColumn: ViewModifier {
    @Environment(\.threadColumn) private var column
    let leading: Double

    func body(content: Content) -> some View {
        content
            .environment(\.threadColumn, column.inset(by: leading))
            .padding(.leading, leading)
    }
}

extension View {
    func insetColumn(by leading: Double) -> some View { modifier(InsetColumn(leading: leading)) }
}
