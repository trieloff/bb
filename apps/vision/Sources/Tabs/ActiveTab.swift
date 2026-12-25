import SwiftUI

/// What's pinned, what's unread and what works.
struct ActiveTab: View {
    let shell: WebShell

    var body: some View {
        TabFrame(shell: shell, tab: .active) { _ in ActiveList() }
    }
}

private struct ActiveList: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    /// An unread thread stays in the list while the person reads it.
    @State private var opened: String?
    @State private var showsAllWorking = false
    @State private var showsAllUnread = false

    /// The unread ones are what the person came for; those that work can wait.
    private static let fewUnread = 8
    private static let fewWorking = 4

    var body: some View {
        let board = model.board
        let lists = ThreadLists(
            threads: board.threads, decisions: board.decisions, attention: board.desk.attention,
            opened: opened, at: board.time)
        let isEmpty = lists.pinned.isEmpty && lists.working.isEmpty && lists.unread.isEmpty
        ThreadList(tab: .active, families: lists.unread + lists.working) {
            if !lists.pinned.isEmpty {
                Section { PinnedCards(families: lists.pinned, places: lists.places) }
                    // They go on past the edge of the window.
                    .listSectionMargins(.horizontal, 0)
                    .listSectionMargins(.top, 0)
            }
            if !lists.unread.isEmpty { unread(lists.unread, lists.places) }
            if !lists.working.isEmpty { working(lists.working, lists.places) }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if isEmpty {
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

    private func working(
        _ families: [ThreadFamily], _ places: ThreadLists.Places
    ) -> some View {
        section(
            families, first: Self.fewWorking, .working, places, isOpen: $showsAllWorking
        ) { ListHeading(title: "Working", count: families.count) }
    }

    private func unread(_ families: [ThreadFamily], _ places: ThreadLists.Places) -> some View {
        let news = families.filter(\.isUnread)
        return section(
            families, first: Self.fewUnread, .unread, places, isOpen: $showsAllUnread
        ) {
            ListHeading(title: "Unread", count: news.count) {
                if !news.isEmpty { ReadUnreadButton(families: news) }
            }
        }
    }

    private func section(
        _ families: [ThreadFamily], first: Int, _ style: ThreadRow.Style,
        _ places: ThreadLists.Places, isOpen: Binding<Bool>, @ViewBuilder heading: () -> some View
    ) -> some View {
        // "1 more" would take as much room as the one.
        let isLong = families.count > first + 1
        return Section {
            ThreadRows(
                families: isLong && !isOpen.wrappedValue ? Array(families.prefix(first)) : families,
                style: style, places: places)
            if isLong { MoreRow(count: families.count - first, isOpen: isOpen) }
        } header: {
            heading()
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

/// The pinned threads side by side, each with when it's due or what it waits for.
private struct PinnedCards: View {
    let families: [ThreadFamily]
    let places: ThreadLists.Places

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(families) { PinnedCard(family: $0, sign: places.signs[$0.id]) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .scrollIndicators(.hidden)
        // They go to the edge of a phone, but not below what an iPhone Duo has there.
        .scrollClipDisabled()
        .mask { Rectangle().padding(-16) }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .selectionDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pinned")
    }
}

private struct PinnedCard: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.threadHand) private var hand
    @Environment(\.threadLinks) private var links
    let family: ThreadFamily
    let sign: Attention.Entry.Kind?

    private var thread: ThreadSummary { family.thread }

    var body: some View {
        Button { links?.open(thread) } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: "pin.fill")
                        .imageScale(.small)
                        .foregroundStyle(Shade.softWords)
                    Text(thread.title.withoutCoordinator)
                        .fontWeight(.semibold)
                        .foregroundStyle(Shade.words)
                }
                if let state { state.font(.subheadline).foregroundStyle(Shade.softWords) }
            }
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: RowSize.least + 4, maxHeight: .infinity, alignment: .leading)
            .frame(maxWidth: 260, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
            .background(paper, in: .rect(cornerRadius: 18))
            .contentShape(.rect(cornerRadius: 18))
            .contentShape(.contextMenuPreview, .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(thread.title)
        .accessibilityValue(
            [sign?.spoken, words == sign?.spoken ? nil : words.nonEmpty].compactMap(\.self)
                .joined(separator: ", "))
        .contentShape(.hoverEffect, .rect(cornerRadius: 18))
        .hoverEffect()
        .contextMenu {
            if let hand, let links {
                ThreadMenu(
                    family: family, hand: hand, link: links.link(thread),
                    openInWindow: { links.openInWindow(thread) }, select: nil, next: { nil })
            }
        }
        .task(id: thread.id) { await model.board.news.readSchedule(of: thread.id) }
    }

    /// What the system has behind a list's rows, which isn't the same beside a thread.
    private var paper: AnyShapeStyle {
        #if os(iOS)
            if !places.isStacked { return AnyShapeStyle(Color(uiColor: .tertiarySystemFill)) }
        #endif
        return AnyShapeStyle(Shade.paper)
    }

    private var state: Text? {
        if let sign {
            return Text(
                "\(Text(Image(systemName: sign.symbol)).foregroundStyle(sign.shade)) \(words)")
        }
        return words.nonEmpty.map { Text($0) }
    }

    /// Only what bb says: that it works, what it waits for, or when it's due.
    private var words: String {
        if let status = family.status(with: sign) { return status }
        if let date = model.board.news.schedules[thread.id] {
            return date.appointment(from: model.board.time)
        }
        return thread.isUnread ? "Unread" : ""
    }
}

extension Date {
    /// "14:30", "Tomorrow 09:00", "Monday 08:00" or "3 Mar 08:00".
    func appointment(from now: Date) -> String {
        wakeTime(from: now).replacing(", ", with: " ").capitalizedFirst
    }
}
