import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// What's in the Inbox's list is in the middle of what one sees of it.
@MainActor
struct InboxColumnTests {
    @Test func countsFromTheListsOwnEdges() {
        let covered = EdgeInsets(top: 52, leading: 270, bottom: 0, trailing: 0)
        let column = InboxColumn(width: 1030, covered: covered)
        #expect(column.leading == 461)
        #expect(column.trailing == 191)
        #expect(InboxColumn(width: 680, covered: covered) == InboxColumn())
    }

    /// On a Mac it began right at the sidebar, with twice the margin at its other side.
    @Test(arguments: [(0.0, 0.0), (270, 0), (0, 270)])
    func isInTheMiddleBesideASidebar(leading: Double, trailing: Double) async throws {
        let staged = try StagedWindow(size: CGSize(width: 1300, height: 600))
        var row = CGRect.zero
        let seen = 1300 - leading - trailing
        let column = InboxColumn(
            width: seen, covered: EdgeInsets(top: 0, leading: leading, bottom: 0, trailing: trailing))
        staged.window.rootViewController = UIHostingController(
            rootView: List {
                Section {
                    Color.clear.frame(height: 50)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { row = $0 }
                        .modifier(BareRow())
                }
                .sections(in: column)
            }
            .listStyle(.insetGrouped)
            .safeAreaPadding(.leading, leading)
            .safeAreaPadding(.trailing, trailing))
        staged.window.isHidden = false
        #expect(
            await soon { abs(row.midX - leading - seen / 2) < 1 && abs(row.width - 648) < 1 },
            "It's at \(row)")
    }
}
