import SwiftUI

/// What works, what's unread and what's pinned.
struct ActiveTab: View {
    let shell: WebShell

    var body: some View {
        TabFrame(shell: shell, tab: .active) { _ in
            ThreadList(tab: .active) { family in
                guard family.shelf.parking == nil, !family.shelf.isOfCoordinators else {
                    return false
                }
                return family.shelf == .pinned || family.shelf == .now || family.state != .idle
                    || family.isUnread
            } placeholder: {
                ContentUnavailableView(
                    "Nothing works right now", systemImage: AppTab.active.symbol,
                    description: Text("Threads that work or have news show up here."))
            }
        }
    }
}
