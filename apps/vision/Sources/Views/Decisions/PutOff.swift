import SwiftUI

/// What the person put off, single things and whole threads: how much that is and
/// when the next of it comes back, with a way there.
struct SnoozedLine: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let focus: InboxFocus

    var body: some View {
        let things = model.board.desk.attention?.later ?? []
        VStack(spacing: 0) {
            if let next = things.first {
                line(
                    Image(systemName: "moon.zzz"), "\(things.count == 1 ? "1 decision" : "\(things.count) decisions") snoozed",
                    next: next.until) { focus.sheet = .later }
                    .accessibilityIdentifier("put-off")
            }
            if let (count, next) = snoozed {
                line(
                    ProgressRing(sign: .snooze(since: next.since, until: next.until)), "\(count == 1 ? "1 thread" : "\(count) threads") snoozed",
                    next: next.until) { places.search(.snoozed) }
                    .accessibilityHint("Shows them in Search")
                    .accessibilityIdentifier("snoozed")
            }
        }
    }

    private func line(
        _ sign: some View, _ words: String, next: Date, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                sign.frame(width: 24)
                let time = next.wakeTime(from: .now)
                ViewThatFits(in: .horizontal) {
                    Text("\(words), \(time)").lineLimit(1)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(words)
                        Text(time).font(.subheadline)
                    }
                    .padding(.vertical, 4)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.caption.bold())
            }
            .foregroundStyle(Shade.softWords)
            .padding(.horizontal, 8)
            .frame(minHeight: InboxSize.target)
            .contentShape(.rect(cornerRadius: 16))
            .lightsUp(in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(words), next \(next.comeback())")
    }

    private var snoozed: (Int, Decisions.Snooze)? {
        guard let decisions = model.board.decisions else { return nil }
        let times = model.board.threads.filter { decisions.isSnoozed($0, at: model.board.time) }
            .compactMap { decisions.snoozes[$0.id] }
        return times.min { $0.until < $1.until }.map { (times.count, $0) }
    }
}

extension Date {
    /// "at 16:00", or "tomorrow, 09:00" where that says when it is.
    func comeback(from now: Date = .now) -> String {
        let words = wakeTime(from: now)
        return Calendar.current.isDate(self, inSameDayAs: now) ? "at \(words)" : words
    }
}

/// The single things that were put off, each with a way to have it back now.
struct PutOffList: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let focus: InboxFocus

    var body: some View {
        let things = model.board.desk.attention?.later ?? []
        NavigationStack {
            List(things) { thing in
                HStack(spacing: 12) {
                    Image(systemName: thing.entry.kind.symbol)
                        .signed(in: thing.entry.kind.shade)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(thing.entry.text)
                        Text("\(thing.entry.name), \(thing.until.wakeTime(from: .now))")
                            .font(.subheadline)
                            .foregroundStyle(Shade.softWords)
                    }
                    Spacer(minLength: 0)
                    Button("Wake") { Task { await focus.bringBack(thing.entry, on: model.board) } }
                        .buttonStyle(AttentionButtonStyle(tone: .plain, height: 40))
                        .disabled(model.board.deciding[thing.entry.threadID] != nil)
                        .accessibilityLabel("Wake \(thing.entry.text)")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("put-off-thing")
            }
            .navigationTitle("Snoozed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", role: .cancel) { dismiss() }
                }
            }
        }
        #if !os(visionOS)
            .presentationDetents([.medium, .large])
        #endif
        .onChange(of: things.isEmpty) { _, isEmpty in if isEmpty { dismiss() } }
    }
}
