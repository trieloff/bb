import SwiftUI

/// What's pinned, what's unread and what's busy.
struct WorkTab: View {
    let shell: WebShell

    var body: some View {
        TabFrame(shell: shell, tab: .work) { _ in WorkList() }
    }
}

private struct WorkList: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.scenePhase) private var phase
    /// Unread threads the person opened. As in Mail, they stay where they were until the
    /// person leaves the list, for it to be the same when they come back from one.
    @State private var opened: Set<String> = []

    var body: some View {
        let board = model.board
        let lists = ThreadLists(
            threads: board.threads, decisions: board.decisions, attention: board.desk.attention,
            opened: opened, at: board.time)
        let families = lists.pinned + lists.unread + lists.working
        ThreadList(tab: .work, families: families) {
            section("Pinned", lists.pinned, lists.places)
            let news = lists.unread.filter(\.isUnread)
            section("Unread", lists.unread, lists.places, count: news.count) {
                if !news.isEmpty { ReadUnreadButton(families: news) { opened = [] } }
            }
            section("Busy", lists.working, lists.places)
        }
        #if os(visionOS)
            // On glass, the headings of a plain list have grounds of their own.
            .listStyle(.insetGrouped)
        #else
            #if targetEnvironment(macCatalyst)
                // Here as well.
                .listStyle(.grouped)
            #else
                .listStyle(.plain)
            #endif
            .scrollContentBackground(.hidden)
            .background(Shade.ground)
        #endif
        .overlay {
            if families.isEmpty {
                ListStatus {
                    ContentUnavailableView("All quiet", systemImage: AppTab.work.symbol)
                }
            }
        }
        .onChange(of: places.threads[.work]?.threadID, initial: true) { _, id in
            guard let id, let family = families.first(where: { $0.contains(id) }) else { return }
            if family.isUnread { opened.insert(family.speaker.id) }
        }
        .onChange(of: places.tab) { _, tab in
            if tab != .work, places.threads[.work] == nil { opened = [] }
        }
        .onChange(of: phase) { _, phase in
            if phase == .background, places.threads[.work] == nil { opened = [] }
        }
        .onChange(of: busyAgain(in: families)) { _, busy in opened.subtract(busy) }
    }

    /// Those the person gave something to do, while a thread covers the list.
    private func busyAgain(in families: [ThreadFamily]) -> Set<String> {
        guard places.isStacked, places.threads[.work] != nil, !opened.isEmpty else { return [] }
        return opened.intersection(families.filter(\.isWorking).flatMap(\.everyone).map(\.id))
    }

    @ViewBuilder
    private func section(
        _ title: String, _ families: [ThreadFamily], _ places: ThreadLists.Places,
        count: Int? = nil, @ViewBuilder trailing: () -> some View = { EmptyView() }
    ) -> some View {
        if !families.isEmpty {
            Section {
                WorkRows(families: families, places: places, opened: opened)
            } header: {
                ListHeading(title: title, count: count ?? families.count, trailing: trailing)
            }
        }
    }
}

/// Reads what's unread, as if each had been opened.
private struct ReadUnreadButton: View {
    @Environment(\.threadHand) private var hand
    let families: [ThreadFamily]
    let onRead: () -> Void

    var body: some View {
        Button("Read all") {
            onRead()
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
