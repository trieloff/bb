import SwiftUI

/// Cards of one height side by side. A single one stands in the text's column;
/// several go from edge to edge of the window, the first one where the text begins.
struct GalleryStrip<Item: Identifiable, Card: View>: View where Item.ID: Hashable & Sendable {
    @Environment(\.threadColumn) private var column
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let items: [Item]
    var alignment = HorizontalAlignment.leading
    /// Whether to begin at the end, and go along with what's added there.
    var isLive = false
    let width: (Item) -> Double
    @ViewBuilder let card: (Item) -> Card
    /// Whether the person left it at its end.
    @State private var isAtEnd = true
    @State private var phase = ScrollPhase.idle

    private var staysAtEnd: Bool { isLive || alignment == .trailing }

    var body: some View {
        if items.count == 1, let item = items.first {
            card(item).frame(maxWidth: .infinity, alignment: .init(horizontal: alignment, vertical: .center))
        } else if alignment == .trailing {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: GalleryCard.gap) { ForEach(items) { card($0) } }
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
    }

    /// Every card has its place from the start. A `LazyHStack` guesses at the widths of
    /// those it hasn't made, and to scroll to its end while another one comes, SwiftUI
    /// went to and fro between a guess and the real end without ever drawing again.
    private var strip: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: GalleryCard.gap) {
                    ForEach(items) { item in
                        CardPlace(width: width(item), isSoon: isSoon(item)) { card(item) }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .contentMargins(.leading, column.lead, for: .scrollContent)
            .contentMargins(.trailing, column.trail, for: .scrollContent)
            .defaultScrollAnchor(staysAtEnd ? .trailing : .leading, for: .initialOffset)
            .onScrollPhaseChange { old, new, context in
                phase = new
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
                guard staysAtEnd, isAtEnd, !new.isAtEnd, phase == .idle || phase == .animating else { return }
                let isNew = new.count > old.count
                withAnimation(isNew && !reducesMotion ? .snappy(duration: 0.3) : nil) {
                    if let last = items.last { reader.scrollTo(last.id, anchor: .trailing) }
                }
            }
        }
        .padding(.leading, -column.lead)
        .padding(.trailing, -column.trail)
    }
}

/// Leaves the room for a card, and only makes it once it's about to show.
private struct CardPlace<Card: View>: View {
    let width: Double
    let isSoon: Bool
    @ViewBuilder let card: Card
    @State private var isNear = false

    var body: some View {
        ZStack {
            if isNear || isSoon { card } else { Color.clear }
        }
        .frame(width: width)
        .onGeometryChange(for: Bool.self) { proxy in
            guard let seen = proxy.bounds(of: .scrollView(axis: .horizontal)) else { return true }
            return proxy.size.width > seen.minX - seen.width && 0 < seen.maxX + seen.width
        } action: {
            if $0 || isSoon { isNear = true }
        }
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
/// A long thread has a lot of strips, and most are never looked at.
struct NearGate<Content: View>: View {
    let height: Double
    @Binding var place: Nearness
    @ViewBuilder let content: Content
    @State private var isMade = false

    var body: some View {
        ZStack {
            if isMade { content } else { Color.clear }
        }
        .frame(height: height)
        .onGeometryChange(for: Nearness.self, of: Nearness.init) { place in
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
