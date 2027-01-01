import SwiftUI

/// The line in a thread's colour at the leading edge of what stands for that thread: its screen,
/// a row, a card. It says which thread it is and never how that stands: it's as wide and as strong
/// whether the thread is read or not, works, has failed or is chosen. A picture of the thread, such
/// as a tile of Work, needs none.
enum ThreadEdge {
    /// Also of a thread's strip in Up next.
    static let width = 6.0
    /// Where something has its place between the line and the words: the dot for news in a list, and
    /// the numbers of a list in a thread.
    static let inRows = 4.0
    /// How far the line and the dot for news reach before the words.
    static let room = 16.0
    /// How far the words are from the line's outer edge on a Mac at most.
    static let margin = 20.0

    /// From where to where the line may be on a Mac, whose rows may begin far before their words.
    /// In a sidebar they begin only just before them, and the line is outside of the row then.
    static func span(of row: CGRect, words: CGRect, in list: CGRect) -> CGRect {
        let first = words.minX - row.minX < room ? list.minX : row.minX
        let last = row.maxX - words.maxX < room ? list.maxX : row.maxX
        let start = max(first, words.minX - margin), end = min(last, words.maxX + margin)
        return CGRect(x: start, y: row.minY, width: max(0, end - start), height: row.height)
    }
}

/// Along the leading edge of all the room there is.
struct EdgeLine: View {
    let colours: SkyColours
    var width = ThreadEdge.width
    /// Those of what it lies on.
    var corners = RectangleCornerRadii()

    var body: some View {
        line
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var line: some View {
        #if os(visionOS)
            // It stands before the box of a picture that gets there, where no clip shape cuts it.
            UnevenRoundedRectangle(cornerRadii: corners, style: .continuous).fill(colours.strip)
                .mask(alignment: .leading) { Rectangle().frame(width: width) }
                .offset(z: 2)
        #else
            Rectangle().fill(colours.strip)
                .frame(width: width)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        #endif
    }
}

extension View {
    /// For a card, which has to cut it at its corners, and for a row on a card. A list's own rows
    /// have `rowEdge`.
    /// - Parameter corner: the card's.
    func threadEdge(_ colours: SkyColours?, width: Double = ThreadEdge.width, corner: Double = 0) -> some View {
        overlay {
            if let colours {
                EdgeLine(
                    colours: colours, width: width,
                    corners: .init(topLeading: corner, bottomLeading: corner, bottomTrailing: corner, topTrailing: corner))
            }
        }
    }
}
