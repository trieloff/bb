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
    @ViewBuilder let card: (Item) -> Card
    @State private var position = ScrollPosition(idType: Item.ID.self)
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

    private struct Extent: Equatable {
        let content, room: Double
        let margins: EdgeInsets
        let count: Int
    }

    private var strip: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: GalleryCard.gap) {
                ForEach(items) { card($0) }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .contentMargins(.leading, column.lead, for: .scrollContent)
        .contentMargins(.trailing, column.trail, for: .scrollContent)
        .defaultScrollAnchor(staysAtEnd ? .trailing : .leading, for: .initialOffset)
        .scrollPosition($position)
        .onScrollPhaseChange { old, new, context in
            phase = new
            // What moves it otherwise isn't the person.
            guard new == .idle, old != .animating else { return }
            let geometry = context.geometry
            isAtEnd =
                geometry.visibleRect.maxX >= geometry.contentSize.width + geometry.contentInsets.trailing - 40
        }
        // Its width is a guess until all cards were there, and grows with new ones. The
        // text's column finds its place as the thread opens.
        .onScrollGeometryChange(for: Extent.self) {
            Extent(
                content: $0.contentSize.width, room: $0.containerSize.width,
                margins: $0.contentInsets, count: items.count)
        } action: { old, new in
            guard staysAtEnd, isAtEnd, phase == .idle || phase == .animating else { return }
            let isNew = new.count > old.count
            withAnimation(isNew && !reducesMotion ? .snappy(duration: 0.3) : nil) { position.scrollTo(edge: .trailing) }
        }
        .padding(.leading, -column.lead)
        .padding(.trailing, -column.trail)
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
        .onGeometryChange(for: Nearness.self) { proxy in
            guard let seen = proxy.bounds(of: .scrollView(axis: .vertical)) else { return .near }
            let own = CGRect(origin: .zero, size: proxy.size)
            // A screen ahead, for it to be ready by the time it's there.
            guard own.maxY > seen.minY - seen.height, own.minY < seen.maxY + seen.height else {
                return .far
            }
            return own.maxY < seen.minY ? .above : .near
        } action: { place in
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
        return column
    }

    /// The one in something with edges of its own.
    func enclosed(by sides: Double) -> ThreadColumn {
        var column = self
        (column.width, column.lead, column.trail) = (max(0, width - sides), 0, 0)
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
