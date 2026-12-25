import SwiftUI

/// All threads, by what's in their name and by where they are.
struct SearchTab: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    @State private var search = ""

    var body: some View {
        TabFrame(shell: shell, tab: .search) { isDesk in
            let list = ThreadList(tab: .search, search: search, lists: belongs) {
                ContentUnavailableView(
                    "No threads", systemImage: "bubble.left.and.text.bubble.right")
            }
            // On the flat half of an iPhone Duo a field would only take room.
            if isDesk {
                list
            } else {
                scoped(list)
            }
        }
    }

    @ViewBuilder
    private func scoped(_ list: some View) -> some View {
        // Only the plugin puts threads away.
        let hasScopes = model.board.decisions != nil || places.scope != .all
        #if os(visionOS)
            // Rows would show through a bar there.
            VStack(spacing: 0) {
                if hasScopes { ScopePicker() }
                list
            }
            // Left to itself, the system shows no field in such a tab's list.
            .searchable(
                text: $search, placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search threads")
        #else
            list
                .safeAreaBar(edge: .top) { if hasScopes { ScopePicker() } }
                .searchable(text: $search, prompt: "Search threads")
        #endif
    }

    private func belongs(_ family: ThreadFamily) -> Bool {
        switch places.scope {
        case .all: true
        case .open: family.shelf.parking == nil
        case .snoozed: family.shelf.parking == .snoozed
        case .settled: family.shelf.parking == .settled
        case .unread: family.isUnread && family.shelf.parking == nil
        case .project(let id, _): family.thread.projectID == id
        }
    }
}

/// Where to search. What a link asked for has a place in front, until the person
/// chooses another.
private struct ScopePicker: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places

    var body: some View {
        @Bindable var places = places
        Picker("Show", selection: $places.scope) {
            ForEach(scopes, id: \.self) { Text(title(of: $0)).tag($0) }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.vertical, 6)
        .accessibilityIdentifier("scope")
    }

    private var scopes: [AppPlaces.Scope] {
        let usual: [AppPlaces.Scope] =
            model.board.decisions == nil ? [.all] : [.all, .open, .snoozed, .settled]
        return usual.contains(places.scope) ? usual : [places.scope] + usual
    }

    private func title(of scope: AppPlaces.Scope) -> String {
        switch scope {
        case .all: "All"
        case .open: "Open"
        case .snoozed: "Snoozed"
        case .settled: "Settled"
        case .unread: "Unread"
        case .project(_, let name): name
        }
    }
}
