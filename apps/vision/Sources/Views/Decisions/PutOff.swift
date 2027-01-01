import SwiftUI

/// What the person put off, single things and whole threads: how much that is and
/// when the next of it comes back, with a way there.
struct SnoozedLine: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let focus: InboxFocus
    /// Whether what comes is right above, with the single things at their times.
    var hasTimeline = false

    var body: some View {
        let things = hasTimeline ? [] : model.board.desk.attention?.later ?? []
        VStack(spacing: 0) {
            if let next = things.first {
                line(
                    Image(systemName: "moon.zzz"), Self.decisions(things.count),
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

    /// "2 decisions snoozed"
    static func decisions(_ count: Int) -> String {
        "\(count == 1 ? "1 decision" : "\(count) decisions") snoozed"
    }

    private func line(
        _ sign: some View, _ words: String, next: Date, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                sign.frame(width: 24)
                let time = next.when(from: .now, in: .sentence)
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
        .accessibilityLabel("\(words), next \(next.when(from: .now, in: .sentence))")
    }

    private var snoozed: (Int, Decisions.Snooze)? {
        guard let decisions = model.board.decisions else { return nil }
        let times = model.board.threads.filter { decisions.isSnoozed($0, at: model.board.time) }
            .compactMap { decisions.snoozes[$0.id] }
        return times.min { $0.until < $1.until }.map { (times.count, $0) }
    }
}

/// The single things that were put off, each with a way to have it back now.
struct PutOffList: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places: AppPlaces?
    let focus: InboxFocus

    var body: some View {
        let things = model.board.desk.attention?.later ?? []
        NavigationStack {
            List(things) { thing in
                HStack(spacing: 12) {
                    ThreadTile(
                        id: thing.entry.paceID, name: thing.entry.name, side: 30,
                        sign: TileSign(symbol: thing.entry.kind.symbol, shade: thing.entry.kind.shade))
                    VStack(alignment: .leading, spacing: 2) {
                        LinkedWords(thing.entry.text, thing.entry.links)
                            .opensLinks(of: thing.entry, shell: focus.shell) { dismiss() }
                        Text("\(thing.entry.name), \(thing.until.when(from: .now, in: .sentence))")
                            .font(.subheadline)
                            .foregroundStyle(Shade.softWords)
                    }
                    Spacer(minLength: 0)
                    Button("Wake") { wake(thing.entry) }
                        .buttonStyle(AttentionButtonStyle(tone: .plain, height: 40))
                        .disabled(model.board.cardCalls.deciding(in: thing.entry.threadID) != nil)
                        .accessibilityLabel("Wake \(thing.entry.text)")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("put-off-thing")
                .contentShape(.rect)
                .contextMenu {
                    Button("Wake", systemImage: "alarm") { wake(thing.entry) }
                        .disabled(model.board.cardCalls.deciding(in: thing.entry.threadID) != nil)
                    PassingItems(parcel: Parcel(thing.entry, on: model.board), shell: focus.shell) {
                        open(thing.entry)
                    }
                    Section {
                        Button("Open thread", systemImage: "arrow.up.right") { open(thing.entry) }
                    }
                }
                .edge(ofThread: thing.entry.paceID, named: thing.entry.name, inList: true)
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

    private func wake(_ entry: Attention.Entry) {
        Task { await focus.bringBack(entry, on: model.board) }
    }

    private func open(_ entry: Attention.Entry) {
        dismiss()
        guard let shell = focus.shell else { return }
        if let places { places.open(entry, in: shell) } else { shell.open(threadID: entry.threadID) }
    }
}
