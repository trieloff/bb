import SwiftUI

/// A window with one thread and what its links lead to, without tabs. What only
/// they have opens in the main window.
struct ThreadFrame: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let reference: ThreadReference

    /// The one its thread is in, for the lack of tabs.
    static let tab = AppTab.active

    var body: some View {
        NavigationStack(path: path) {
            pane(places.path(in: Self.tab).first ?? reference)
                .navigationDestination(for: ThreadReference.self, destination: pane)
        }
        .modifier(DetailsPlace(shell: shell, tab: Self.tab))
        .modifier(PageSheet(shell: shell))
        .modifier(PageFollower(shell: shell))
        .modifier(SaysAloud())
        .onAppear { places.isStacked = false }
    }

    private var path: Binding<[ThreadReference]> {
        Binding {
            Array(places.path(in: Self.tab).dropFirst())
        } set: { next in
            places.setPath(places.path(in: Self.tab).prefix(1) + next, in: Self.tab)
        }
    }

    private func pane(_ thread: ThreadReference) -> some View {
        ThreadPane(shell: shell, tab: Self.tab, thread: thread)
    }
}
