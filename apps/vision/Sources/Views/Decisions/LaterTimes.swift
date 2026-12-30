import SwiftUI

/// A time to come back to something, by how people put it.
struct LaterTime: Equatable, Identifiable {
    let title: String
    let symbol: String
    let date: Date
    var id: String { title }

    private static let evening = 19
    private static let morning = 9

    static func all(from now: Date, in calendar: Calendar = .current) -> [LaterTime] {
        let at = { (hour: Int, day: Date) in
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)
        }
        var times = [
            LaterTime(title: "1 hour", symbol: "hourglass", date: now.addingTimeInterval(3600))
        ]
        // Not where it's about the same as in an hour.
        if let evening = at(evening, now), evening.timeIntervalSince(now) > 5400 {
            times.append(.init(title: "Tonight", symbol: "moon", date: evening))
        }
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else { return times }
        if let date = at(morning, tomorrow) {
            times.append(.init(title: "Tomorrow", symbol: "sun.max", date: date))
        }
        let monday = DateComponents(hour: morning, minute: 0, weekday: 2)
        if calendar.component(.weekday, from: tomorrow) != 2,
            let date = calendar.nextDate(
                after: calendar.startOfDay(for: tomorrow), matching: monday,
                matchingPolicy: .nextTime)
        {
            times.append(.init(title: "Monday", symbol: "calendar", date: date))
        }
        return times
    }
}

/// The menu beside the field for words: when to come back to an entry.
struct EntryMenu: View {
    @Environment(\.isInPanel) private var isInPanel
    @Environment(\.isInBar) private var isInBar
    let focus: InboxFocus
    let entry: Attention.Entry

    var body: some View {
        Menu {
            LaterItems(focus: focus, entry: entry)
            if entry.isOnCard { ThreadItems(focus: focus, entry: entry) }
        } label: {
            let label = Label("Snooze", systemImage: "moon.zzz")
                .font(.body.bold())
                .foregroundStyle(Shade.link)
            if isInBar {
                // The words need the room.
                label.labelStyle(.iconOnly)
                    .frame(width: InboxSize.target, height: InboxSize.target)
                    .contentShape(.circle)
                    .floats(in: .circle, isButton: true)
            } else {
                label.labelStyle(.titleAndIcon)
                    .padding(.horizontal, 16)
                    .frame(minHeight: InboxSize.target)
                    .background(isInPanel ? .hollow : Shade.paper, in: .capsule)
                    .contentShape(.capsule)
                    .lightsUp(in: .capsule)
            }
        }
        .buttonStyle(.plain)
        .fixedSize()
        // Apple Vision Pro takes no name from a menu's own label.
        .accessibilityLabel("Snooze")
        .accessibilityIdentifier("later")
    }
}

/// All that can be done about an entry, for a menu: the same wherever it's held.
struct EntryActions: View {
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let entry: Attention.Entry
    /// Nil where the thread is on show.
    let open: ((Attention.Entry) -> Void)?
    /// Whether the field for words is on show with it.
    var hasField = false

    var body: some View {
        // Several questions are answered on the card.
        if entry.form == nil {
            Section {
                ForEach(entry.choices.filter { $0.effect != .openThread }) { choice in
                    Button {
                        focus.take(choice, for: entry, on: model.board) { open?($0) }
                    } label: {
                        Label(choice.title, systemImage: choice.symbol)
                        if let subtitle = choice.subtitle { Text(subtitle) }
                    }
                }
            }
        }
        if !entry.isOnCard || model.board.desk.canPutOff {
            Menu("Snooze", systemImage: "moon.zzz") { LaterItems(focus: focus, entry: entry) }
        }
        PassingItems(parcel: Parcel(entry, on: model.board), shell: focus.shell, hasReply: !hasField) {
            open?(entry)
        }
        Section {
            if let open {
                Button("Open thread", systemImage: "arrow.up.right") { open(entry) }
            }
            if entry.isOnCard { ThreadItems(focus: focus, entry: entry) }
        }
    }
}

extension View {
    /// What can be done about what waits, where it's held.
    @ViewBuilder
    func holdsActions(
        of stop: Attention.Stop, focus: InboxFocus, besideField: Bool = false,
        open: @escaping (Attention.Entry) -> Void
    ) -> some View {
        if case .one(let entry) = stop {
            contextMenu {
                EntryActions(
                    focus: focus, entry: entry, open: open,
                    hasField: besideField && (entry.replyAction != nil || entry.form != nil))
            }
        } else {
            self
        }
    }
}

/// Puts an entry off: one on a card alone, and otherwise the thread it's about.
struct LaterItems: View {
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let entry: Attention.Entry

    private var board: ThreadBoard { model.board }

    var body: some View {
        if entry.isOnCard {
            if board.desk.canPutOff { TimeItems(focus: focus, entry: entry) }
        } else if board.decisions != nil, let thread = board.thread(entry.threadID) {
            if entry.waitsForAnswer {
                // bb would put the thread off, but not what it asks.
                Section("\(entry.name) needs an answer first") {
                    if entry.isDeclinable, entry.kind == .question { skip }
                    SettleItem(focus: focus, thread: thread)
                }
            } else {
                TimeItems(focus: focus, entry: entry)
                SettleItem(focus: focus, thread: thread)
            }
        } else if entry.isDeclinable {
            skip
        }
    }

    private var skip: some View {
        Button {
            focus.give(entry.act(.decline), to: entry, saying: AnswerWords.skip.receipt, on: board)
        } label: {
            Label(AnswerWords.skip.title, systemImage: AnswerWords.skip.symbol)
        }
    }
}

/// What concerns all of an entry's thread, a level below what concerns the entry.
private struct ThreadItems: View {
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let entry: Attention.Entry

    var body: some View {
        if model.board.decisions != nil, let thread = model.board.thread(entry.threadID) {
            Menu("Whole thread", systemImage: "bubble.left.and.bubble.right") {
                Menu("Snooze", systemImage: "moon.zzz") {
                    TimeItems(focus: focus, entry: entry, withThread: true)
                }
                Button("Clear card…", systemImage: "trash", role: .destructive) {
                    focus.clearing = entry
                }
                SettleItem(focus: focus, thread: thread)
            }
        }
    }
}

/// The times to choose from.
private struct TimeItems: View {
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let entry: Attention.Entry
    var withThread = false

    var body: some View {
        Section {
            ForEach(LaterTime.all(from: .now)) { time in
                Button {
                    focus.putOff(entry, until: time.date, withThread: withThread, on: model.board)
                } label: {
                    Label(time.title, systemImage: time.symbol)
                    Text(time.date.when(from: .now))
                }
            }
            Button("Pick a time…", systemImage: "clock") {
                focus.sheet = .time(entry, withThread: withThread)
            }
        }
    }
}

private struct SettleItem: View {
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let thread: ThreadSummary

    var body: some View {
        // A coordinator stays, so it isn't put away in passing.
        if model.board.decisions?.coordinators[thread.id] == nil {
            let hand = ThreadHand(
                board: model.board, prompt: Binding { focus.prompt } set: { focus.prompt = $0 }
            ) { _, _ in }
            DeedButton(deed: hand.settle(ThreadFamily(thread)) { nil })
        }
    }
}

extension Attention.Entry {
    /// Whether its agent has stopped in the middle to ask.
    var waitsForAnswer: Bool { if case .interaction = source { true } else { false } }
}

/// A time of one's own for later.
struct LaterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let entry: Attention.Entry
    let withThread: Bool
    @State private var date = QuickSnooze.morning(in: 1, from: .now)

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Comes back", selection: $date, in: Date.now.addingTimeInterval(60)...)
                    .datePickerStyle(.graphical)
            }
            .navigationTitle(withThread ? "Snooze thread" : "Snooze")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") {
                        focus.putOff(entry, until: date, withThread: withThread, on: model.board)
                        dismiss()
                    }
                }
            }
        }
        #if !os(visionOS)
            .presentationDetents([.large])
        #endif
    }
}
