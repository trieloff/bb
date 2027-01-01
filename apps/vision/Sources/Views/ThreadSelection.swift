import SwiftUI

/// What a list shows while several threads are selected: how many above it, and
/// what can be done with all of them below.
struct SelectionBars: ViewModifier {
    @Environment(AppModel.self) private var model
    /// The ones selected.
    let families: [ThreadFamily]
    let all: [ThreadFamily]
    @Binding var isPicking: Bool
    @Binding var picked: Set<String>
    let hand: ThreadHand
    /// Begins selecting with these.
    let pick: (Set<String>) -> Void
    @State private var sheet: SelectionSheet?

    func body(content: Content) -> some View {
        content
            .safeAreaBar(edge: .top) { if isPicking { top } }
            #if os(visionOS)
                .safeAreaBar(edge: .bottom) {
                    if isPicking {
                        // A list beside a thread has room for the signs only.
                        HStack(spacing: 0) { actions }
                            .labelStyle(.iconOnly)
                            .buttonBorderShape(.circle)
                            .frame(maxWidth: 320)
                            .padding(8)
                            .glassBackgroundEffect(in: .capsule)
                            .padding(.bottom, 12)
                    }
                }
            #else
                .toolbar { if isPicking { bottom } }
                .toolbarVisibility(isPicking ? .hidden : .automatic, for: .tabBar)
            #endif
            .presentsSheet(item: $sheet) { sheet in
                switch sheet {
                case .reply(let families): GroupReplySheet(families: families) { finish() } onFailure: { pickAgain($0) }
                case .move(let families): MoveSheet(families: families) { finish() }
                }
            }
    }

    private var top: some View {
        HStack {
            let isAll = families.count == all.count
            Button {
                picked = isAll ? [] : Set(all.map(\.id))
            } label: {
                Text(isAll ? "None" : "All").modifier(Reachable(alignment: .leading))
            }
            // Only now, as it would take the text of a message box otherwise.
            .keyboardShortcut("a", modifiers: .command)
            .accessibilityLabel(isAll ? "Select none" : "Select all")
            Spacer()
            Text(families.isEmpty ? "Select threads" : "\(families.count) selected")
                .font(.headline)
                .monospacedDigit()
            Spacer()
            Button(action: finish) {
                Text("Done").bold().modifier(Reachable(alignment: .trailing))
            }
                .keyboardShortcut(.cancelAction)
        }
        .frame(minHeight: RowSize.least)
        .padding(.horizontal, 20)
    }

    private func finish() {
        withAnimation(.unlessStill()) {
            isPicking = false
            picked = []
        }
    }

    /// Those that didn't get a reply, unless the person has begun with others.
    private func pickAgain(_ threads: Set<String>) {
        guard !isPicking else { return }
        pick(threads)
    }

    #if os(iOS)
        @ToolbarContentBuilder
        private var bottom: some ToolbarContent {
            ToolbarItemGroup(placement: .bottomBar) { actions }
        }
    #endif

    @ViewBuilder
    private var actions: some View {
        SelectionActions(families: families, hand: hand, sheet: $sheet, finish: finish)
    }
}

/// As large as a finger or a look needs it, though it's only a word.
private struct Reachable: ViewModifier {
    let alignment: Alignment

    func body(content: Content) -> some View {
        content
            .frame(minWidth: RowSize.least, minHeight: RowSize.least, alignment: alignment)
            .contentShape(.rect)
    }
}

enum SelectionSheet: Identifiable {
    case reply([ThreadFamily])
    case move([ThreadFamily])

    var id: String {
        switch self {
        case .reply: "reply"
        case .move: "move"
        }
    }
}

/// Read, Snooze, Settle and Reply, and the rest under More.
private struct SelectionActions: View {
    @Environment(AppModel.self) private var model
    let families: [ThreadFamily]
    let hand: ThreadHand
    @Binding var sheet: SelectionSheet?
    let finish: () -> Void

    var body: some View {
        let hasPlugin = model.board.decisions != nil
        Group {
            let isUnread = families.contains(where: \.isUnread)
            Button(
                isUnread || families.isEmpty ? "Read" : "Unread",
                systemImage: isUnread || families.isEmpty ? "envelope.open" : "envelope.badge"
            ) {
                hand.setRead(isUnread, isUnread ? families.filter(\.isUnread) : families)
                finish()
            }
            if hasPlugin {
                Spacer()
                Button("Snooze", systemImage: "moon.zzz") {
                    hand.snooze(families)
                    finish()
                }
                .disabled(!families.allSatisfy { $0.isAtRest && $0.shelf.parking == nil })
            }
            Spacer()
            Button(
                model.board.ending.verb, systemImage: model.board.ending.symbol
            ) { hand.archive(families, next: nil) }
            Spacer()
            Button("Reply", systemImage: "arrowshape.turn.up.left") { sheet = .reply(families) }
            Spacer()
            Menu("More", systemImage: "ellipsis") {
                PinAllButton(families: families, hand: hand, finish: finish)
                Button("Move under…", systemImage: "arrow.turn.down.right") {
                    sheet = .move(families)
                }
                NotificationPicker(families: families, hand: hand)
                Section {
                    Button("Delete \(families.count)…", systemImage: "trash", role: .destructive) {
                        hand.delete(families)
                    }
                }
            }
        }
        .disabled(families.isEmpty)
    }
}

private struct PinAllButton: View {
    let families: [ThreadFamily]
    let hand: ThreadHand
    var finish: () -> Void = {}

    var body: some View {
        let isPinning = families.contains { !$0.thread.isPinned }
        Button(isPinning ? "Pin" : "Unpin", systemImage: isPinning ? "pin" : "pin.slash") {
            hand.perform(
                isPinning ? .pin : .unpin, on: families.filter { $0.thread.isPinned != isPinning })
            finish()
        }
    }
}

/// Holding one of several that are selected.
struct SelectionMenu: View {
    @Environment(AppModel.self) private var model
    let families: [ThreadFamily]
    let hand: ThreadHand

    var body: some View {
        let hasPlugin = model.board.decisions != nil
        let isUnread = families.contains(where: \.isUnread)
        ControlGroup {
            Button(
                isUnread ? "Read" : "Unread",
                systemImage: isUnread ? "envelope.open" : "envelope.badge"
            ) { hand.setRead(isUnread, isUnread ? families.filter(\.isUnread) : families) }
            if hasPlugin {
                Button("Snooze", systemImage: "moon.zzz") { hand.snooze(families) }
                    .disabled(!families.allSatisfy { $0.isAtRest && $0.shelf.parking == nil })
            }
            Button(
                model.board.ending.verb, systemImage: model.board.ending.symbol
            ) { hand.archive(families, next: nil) }
        }
        PinAllButton(families: families, hand: hand)
        NotificationPicker(families: families, hand: hand)
        Section {
            Button("Delete \(families.count)…", systemImage: "trash", role: .destructive) {
                hand.delete(families)
            }
        }
    }
}

/// The same words to several threads.
private struct GroupReplySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let families: [ThreadFamily]
    let onSend: () -> Void
    let onFailure: (Set<String>) -> Void
    @State private var reply = GroupReply()
    @FocusState private var isWriting: Bool

    var body: some View {
        NavigationStack {
            TextField("Message", text: $reply.text, axis: .vertical)
                .accessibilityLabel("Message")
                .lineLimit(5...)
                .focused($isWriting)
                .padding()
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle(title)
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Send", systemImage: "arrow.up", action: send)
                            .disabled(!reply.canSend)
                            .keyboardShortcut(.return, modifiers: .command)
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            reply.begin(for: families.map(\.thread), on: model.board)
            isWriting = true
        }
    }

    private var title: String {
        families.count == 1 ? "Reply" : "Reply to \(families.count) threads"
    }

    private func send() {
        guard let sending = reply.send(to: families.map(\.thread), on: model.board) else { return }
        dismiss()
        onSend()
        Task {
            let left = await sending.value
            if !left.isEmpty { onFailure(left) }
        }
    }
}

/// Which thread the selected ones should be listed under.
private struct MoveSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let families: [ThreadFamily]
    let onMove: () -> Void
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List {
                if search.isEmpty, families.contains(where: { $0.thread.parentID != nil }) {
                    Button("No other thread") { move(under: nil) }
                }
                ForEach(targets) { thread in
                    Button { move(under: thread.id) } label: {
                        HStack(spacing: 12) {
                            ThreadTile(id: thread.id, name: thread.title, side: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(thread.title).lineLimit(2)
                                Text(thread.projectName).font(.subheadline).foregroundStyle(Shade.softWords)
                            }
                        }
                        .frame(minHeight: RowSize.least)
                    }
                    .edge(ofThread: thread.id, named: thread.title, inList: true)
                }
            }
            .foregroundStyle(.primary)
            .overlay {
                if targets.isEmpty { ContentUnavailableView.search(text: search) }
            }
            .searchable(text: $search, prompt: "Threads")
            .navigationTitle("Move under")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
        }
    }

    /// Not the ones moved, nor any below those: a thread can't be above itself.
    private var targets: [ThreadSummary] {
        let moved = Set(families.flatMap(\.ids))
        let projects = Set(families.map(\.thread.projectID))
        let coordinators = model.board.decisions?.coordinators ?? [:]
        return model.board.threads
            .filter { thread in
                !moved.contains(thread.id) && projects == [thread.projectID]
                    && (search.isEmpty || thread.title.localizedStandardContains(search))
            }
            .sorted {
                let (first, second) = (coordinators[$0.id] != nil, coordinators[$1.id] != nil)
                return first != second ? first : $0.updatedAt > $1.updatedAt
            }
    }

    private func move(under id: String?) {
        Task { await model.board.perform(on: families.map(\.thread)) { _ in .move(under: id) } }
        dismiss()
        onMove()
    }
}
