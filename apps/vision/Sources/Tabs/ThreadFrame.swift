import SwiftUI

/// A window with one thread and what its links lead to, without tabs. What only
/// they have opens in the main window.
struct ThreadFrame<Controls: ToolbarContent>: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let reference: ThreadReference
    /// What the window's bar has besides the thread's own.
    @ToolbarContentBuilder let controls: Controls

    private var tab: AppTab { AppPlaces.tabOfWindow }

    var body: some View {
        frame
        #if targetEnvironment(macCatalyst)
            .modifier(MacInspector(shell: shell, tab: tab))
        #elseif os(visionOS)
            .modifier(DetailsPlace(shell: shell, tab: tab))
        #else
            .modifier(FloatingSidebars(shell: shell, tab: tab))
        #endif
        .modifier(PageSheet(shell: shell))
        .modifier(PageFollower(shell: shell))
        .modifier(ReadsAhead(shell: shell))
        .modifier(SaysAloud())
        .modifier(InboxSheets(focus: shell.inbox) { shell.open(threadID: $0.threadID) })
        .onAppear { places.isStacked = false }
        .onChange(of: shell.isSignedIn) { Task { await shell.signedIn() } }
        .onChange(of: ObjectIdentifier(shell), initial: true) { shell.inbox.unfolds = true }
    }

    private var frame: some View {
        #if targetEnvironment(macCatalyst)
            MacThreadFrame { stack }
        #else
            stack
        #endif
    }

    private var stack: some View {
        NavigationStack(path: path) {
            pane(places.path(in: tab).first ?? reference)
                .navigationDestination(for: ThreadReference.self, destination: pane)
        }
    }

    private var path: Binding<[ThreadReference]> {
        Binding {
            Array(places.path(in: tab).dropFirst())
        } set: { next in
            places.setPath(places.path(in: tab).prefix(1) + next, in: tab)
        }
    }

    private func pane(_ thread: ThreadReference) -> some View {
        ThreadPane(shell: shell, tab: tab, thread: thread)
            #if targetEnvironment(macCatalyst)
                .showsOnlyBarButtons()
            #endif
            .toolbar { controls }
    }
}

extension AppPlaces {
    /// The one the thread of such a window is in, for the lack of tabs.
    static let tabOfWindow = AppTab.work
}
