import SwiftUI

/// The column that all of the Inbox's cards have, for what's in a list: that is as wide as the
/// screen, with its scroll bar at the edge. It also goes on below a sidebar, and counts the
/// margins of its sections from its own edges, not from the sidebar's.
struct InboxColumn: Equatable, Sendable {
    /// Between the list's edges and what's in it. Nil where there's no room for more than the
    /// list's own margins, which the system keeps clear of a sidebar.
    private(set) var leading: CGFloat?
    private(set) var trailing: CGFloat?

    init() {}

    /// - Parameter width: what's left of the list beside what covers it.
    init(width: Double, covered: EdgeInsets) {
        guard width > InboxSize.measure else { return }
        let margin = (width - InboxSize.measure) / 2 + 16
        leading = covered.leading + margin
        trailing = covered.trailing + margin
    }
}

extension View {
    /// Keeps a list's sections in it.
    func sections(in column: InboxColumn) -> some View {
        listSectionMargins(.leading, column.leading).listSectionMargins(.trailing, column.trailing)
    }
}
