import SwiftUI

/// Keeps the window's one page on what the person looks at, and the window on
/// where the page went by itself: by a link, or to a thread just started.
struct PageFollower: ViewModifier {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    /// Where the window sent the page last, until the page goes elsewhere.
    @State private var sent: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: places.wanted, initial: true) { _, wanted in
                guard let wanted, !isThere(wanted) else { return }
                sent = wanted
                shell.open(wanted)
            }
            .onChange(of: shell.path) { _, path in
                // Something else may be wanted by now, as when the Inbox comes
                // with the last card and goes on to the one asked for.
                let wasSent = path == sent
                sent = nil
                guard !wasSent, !places.isSheetClosing, !(places.wanted.map(isThere) ?? false)
                else { return }
                follow(path)
            }
            .onChange(of: ObjectIdentifier(shell), initial: true) {
                shell.onToggleList = { [weak places] in
                    guard let places else { return }
                    if places.isStacked { places.leave() } else { places.showsList.toggle() }
                }
            }
    }

    /// A thread has an address with its project and one without.
    private func isThere(_ path: String) -> Bool {
        if path == shell.path { return true }
        guard let thread = shell.thread else { return false }
        return ThreadReference(profileID: shell.profile.id, path: path)?.threadID == thread.threadID
    }

    private func follow(_ path: String) {
        if let thread = shell.thread {
            places.page = nil
            places.follow(thread)
        } else if places.page != nil || path != "/" {
            places.page = path
        } else {
            // It went home from a thread that's gone.
            places.leave()
        }
    }
}
