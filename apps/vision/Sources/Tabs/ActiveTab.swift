import SwiftUI

/// What's pinned, what's unread and what's busy.
struct ActiveTab: View {
    let shell: WebShell

    var body: some View {
        TabFrame(shell: shell, tab: .active) { _ in ActiveList() }
    }
}

private struct ActiveList: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    /// An unread thread stays where it is while the person reads it.
    @State private var opened: String?
    /// What each row has open below it.
    @State private var parts: [String: ActivePart] = [:]

    var body: some View {
        let board = model.board
        let lists = ThreadLists(
            threads: board.threads, decisions: board.decisions, attention: board.desk.attention,
            opened: opened, at: board.time)
        let families = lists.pinned + lists.unread + lists.working
        ThreadList(tab: .active, families: families) {
            section("Pinned", lists.pinned, lists.places)
            section("Unread", lists.unread, lists.places) {
                let news = lists.unread.filter(\.isUnread)
                if !news.isEmpty { ReadUnreadButton(families: news) }
            }
            section("Busy", lists.working, lists.places)
        }
        .listStyle(.insetGrouped)
        .overlay {
            if families.isEmpty {
                ListStatus {
                    ContentUnavailableView("All quiet", systemImage: AppTab.active.symbol)
                }
            }
        }
        .onChange(of: places.threads[.active]?.threadID, initial: true) { _, id in
            opened = id.flatMap { id in lists.unread.contains { $0.contains(id) } ? id : nil }
        }
        .task(id: places.threads[.active]?.threadID) {
            // The page has read the thread by then, or it was left.
            if places.threads[.active] != nil { try? await Task.sleep(for: .seconds(2)) }
            if !Task.isCancelled { await board.refresh() }
        }
    }

    @ViewBuilder
    private func section(
        _ title: String, _ families: [ThreadFamily], _ places: ThreadLists.Places,
        @ViewBuilder trailing: () -> some View = { EmptyView() }
    ) -> some View {
        if !families.isEmpty {
            Section {
                ActiveRows(families: families, places: places, parts: $parts)
            } header: {
                ListHeading(title: title, count: families.count, trailing: trailing)
            }
        }
    }
}

/// Reads what's unread, as if each had been opened.
private struct ReadUnreadButton: View {
    @Environment(\.threadHand) private var hand
    let families: [ThreadFamily]

    var body: some View {
        Button("Read all") {
            // So many aren't read by a slip of the finger.
            if families.count > 10 {
                hand?.ask(.read(families.flatMap(\.unreadThreads)))
            } else {
                hand?.setRead(true, families)
            }
        }
        .buttonStyle(RoomyButtonStyle(height: RowSize.least))
        .padding(.vertical, -10)
    }
}

extension Date {
    /// "14:30", "Tomorrow 09:00", "Monday 08:00" or "3 Mar 08:00".
    func appointment(from now: Date) -> String {
        wakeTime(from: now).replacing(", ", with: " ").capitalizedFirst
    }
}
