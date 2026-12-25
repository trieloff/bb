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
            LaterTime(title: "In 1 hour", symbol: "hourglass", date: now.addingTimeInterval(3600))
        ]
        // Not where it's about the same as in an hour.
        if let evening = at(evening, now), evening.timeIntervalSince(now) > 5400 {
            times.append(.init(title: "This evening", symbol: "moon.fill", date: evening))
        }
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else { return times }
        if let date = at(morning, tomorrow) {
            times.append(.init(title: "Tomorrow morning", symbol: "sun.max.fill", date: date))
        }
        let monday = DateComponents(hour: morning, minute: 0, weekday: 2)
        if calendar.component(.weekday, from: tomorrow) != 2,
            let date = calendar.nextDate(
                after: calendar.startOfDay(for: tomorrow), matching: monday,
                matchingPolicy: .nextTime)
        {
            times.append(.init(title: "On Monday", symbol: "calendar", date: date))
        }
        return times
    }
}

/// The menu beside the field for words: when to come back to an entry, or all that
/// can be done about it.
struct EntryMenu: View {
    @Environment(\.isInPanel) private var isInPanel
    let focus: InboxFocus
    let entry: Attention.Entry
    let open: ((Attention.Entry) -> Void)?

    var body: some View {
        let hasAll = entry.actsFromMenu
        Menu {
            if hasAll {
                EntryActions(focus: focus, entry: entry, open: open)
            } else {
                LaterItems(focus: focus, entry: entry)
            }
        } label: {
            Label(hasAll ? "Actions" : "Later", systemImage: hasAll ? "ellipsis" : "clock")
                .labelStyle(.titleAndIcon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Shade.link)
                .padding(.horizontal, 16)
                .frame(minHeight: InboxSize.target)
                .background(isInPanel ? .hollow : Shade.paper, in: .capsule)
                .contentShape(.capsule)
                .lightsUp(in: .capsule)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityIdentifier(hasAll ? "actions" : "later")
    }
}

/// All that can be done about an entry, for a menu: the same wherever it's held.
struct EntryActions: View {
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let entry: Attention.Entry
    /// Nil where the thread is on show.
    let open: ((Attention.Entry) -> Void)?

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
        Section {
            Menu("Later", systemImage: "clock") { LaterItems(focus: focus, entry: entry) }
            if let open {
                Button("Open the thread", systemImage: "arrow.up.right") { open(entry) }
            }
        }
    }
}

extension View {
    /// What can be done about what waits, where it's held.
    @ViewBuilder
    func holdsActions(
        of stop: Attention.Stop, focus: InboxFocus, open: @escaping (Attention.Entry) -> Void
    ) -> some View {
        if case .one(let entry) = stop {
            contextMenu { EntryActions(focus: focus, entry: entry, open: open) }
        } else {
            self
        }
    }
}

/// Puts what an entry is about off, or out of the way for good.
struct LaterItems: View {
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let entry: Attention.Entry

    private var board: ThreadBoard { model.board }
    private var thread: ThreadSummary? { board.thread(entry.threadID) }

    var body: some View {
        if let thread, board.decisions != nil {
            if entry.waitsForAnswer {
                // bb would put the thread off, but not what it asks.
                Section("\(entry.name) stands still until it has an answer, so this can’t wait") {
                    ways(thread)
                }
            } else {
                Section {
                    ForEach(LaterTime.all(from: .now)) { time in
                        Button {
                            Task { await board.perform(.snooze(until: time.date), on: thread) }
                        } label: {
                            Label(time.title, systemImage: time.symbol)
                            Text(time.date.wakeTime(from: .now))
                        }
                    }
                    Button("Pick a time…", systemImage: "clock") { focus.sheet = .time(entry) }
                }
                Section { ways(thread) }
            }
        } else if entry.isDeclinable {
            skip
        }
    }

    @ViewBuilder
    private func ways(_ thread: ThreadSummary) -> some View {
        if entry.isDeclinable, entry.kind == .question { skip }
        if case .card = entry.source {
            Button("Clear the card…", systemImage: "trash", role: .destructive) {
                focus.clearing = entry
            }
        }
        // A coordinator stays, so it isn't put away in passing.
        if board.decisions?.coordinators[thread.id] == nil {
            SettleButton(
                family: ThreadFamily(thread),
                hand: ThreadHand(
                    board: board, prompt: Binding { focus.prompt } set: { focus.prompt = $0 }
                ) { _, _ in }
            ) { nil }
        }
    }

    private var skip: some View {
        Button {
            focus.give(entry.act(.decline), to: entry, saying: "Skipped", on: board)
        } label: {
            Label("Skip it", systemImage: "arrow.forward.to.line")
            Text("\(entry.name) goes on without an answer")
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
    let entry: Attention.Entry
    @State private var date = QuickSnooze.morning(in: 1, from: .now)

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Comes back", selection: $date, in: Date.now.addingTimeInterval(60)...)
                    .datePickerStyle(.graphical)
            }
            .navigationTitle("Later")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") {
                        if let thread = model.board.thread(entry.threadID) {
                            Task { await model.board.perform(.snooze(until: date), on: thread) }
                        }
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

/// How much is put off and when the next of it comes back, with a way there.
struct SnoozedLine: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places

    var body: some View {
        if let (count, next) = snoozed {
            Button {
                places.search(.snoozed)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                    Text("\(count) snoozed, next \(Self.time(next))")
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                .foregroundStyle(Shade.softWords)
                .padding(.horizontal, 8)
                .frame(minHeight: InboxSize.target)
                .contentShape(.rect(cornerRadius: 16))
                .lightsUp(in: .rect(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows them in Search")
            .accessibilityIdentifier("snoozed")
        }
    }

    /// "at 16:00", or "tomorrow, 09:00" where that says when it is.
    private static func time(_ date: Date) -> String {
        let words = date.wakeTime(from: .now)
        return Calendar.current.isDateInToday(date) ? "at \(words)" : words
    }

    private var snoozed: (Int, Date)? {
        guard let decisions = model.board.decisions else { return nil }
        let times = model.board.threads.filter { decisions.isSnoozed($0, at: model.board.time) }
            .compactMap { decisions.snoozes[$0.id]?.until }
        return times.min().map { (times.count, $0) }
    }
}
