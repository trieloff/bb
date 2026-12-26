import SwiftUI

/// What a row in Active has below it, one at a time.
enum ActivePart: String, CaseIterable, Identifiable {
    case decisions, queue, jobs, threads

    var id: Self { self }

    var symbol: String {
        switch self {
        case .decisions: Attention.Entry.Kind.question.symbol
        case .queue: "text.append"
        case .jobs: "gearshape.2"
        case .threads: "arrow.triangle.branch"
        }
    }

    func spoken(_ count: Int?) -> String {
        let one =
            switch self {
            case .decisions: "decision"
            case .queue: "queued message"
            case .jobs: "job"
            case .threads: "subthread"
            }
        guard let count else { return one + "s" }
        return count == 1 ? "1 \(one)" : "\(count) \(one)s"
    }
}

/// The rows of a section in Active.
struct ActiveRows: View {
    @Environment(\.threadHand) private var hand
    @Environment(\.threadOrder) private var order
    let families: [ThreadFamily]
    let places: ThreadLists.Places
    /// Those that stay as they were, though they were read.
    let opened: Set<String>
    @Binding var parts: [String: ActivePart]

    var body: some View {
        ForEach(families) { family in
            ActiveRow(
                family: family, place: places.names[family.id], sign: places.signs[family.id],
                opened: family.contains(anyOf: opened) ? opened : [], chosen: $parts[family.id]
            )
            .tag(family.id)
            .modifier(RowPlace(id: family.id))
            .modifier(ThreadSwipeActions(family: family, hand: hand) { order.next(after: family.id) })
        }
    }
}

/// A thread with what goes on around it: what it asks, what waits to be sent, what
/// runs for it, and the threads it started. Each is dealt with right here.
private struct ActiveRow: View {
    @Environment(AppModel.self) private var model
    let family: ThreadFamily
    let place: String?
    let sign: Attention.Entry.Kind?
    let opened: Set<String>
    @Binding var chosen: ActivePart?

    private var board: ThreadBoard { model.board }
    private var thread: ThreadSummary { family.thread }

    var body: some View {
        let entries = entries
        let segments = segments(entries)
        VStack(alignment: .leading, spacing: 0) {
            ThreadRow(
                row: ThreadListRow(family: family, depth: 0, isOpen: false), style: style,
                place: place, sign: sign, opened: opened, due: appointments.first?.date, onFold: nil)
            if !segments.isEmpty {
                PartsControl(segments: segments, chosen: $chosen)
                    .padding(.top, 6)
                    .padding(.bottom, 2)
                if let chosen, segments.contains(where: { $0.part == chosen }) {
                    part(chosen, entries)
                        .padding(.top, 4)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("part-\(chosen.rawValue)")
                }
            }
        }
        .task(id: thread.id) { await board.news.readAppointments(of: thread.id) }
        .task(id: Following(id: thread.id, isOn: hasWork)) {
            if hasWork { await board.news.followStep(of: thread.id) }
        }
        .task(id: Following(id: thread.id, isOn: thread.hasQueue)) {
            if thread.hasQueue { await board.news.followQueue(of: thread) }
        }
    }

    private struct Following: Equatable {
        let id: String
        let isOn: Bool
    }

    private var style: ThreadRow.Style {
        if family.isUnread { return .unread }
        return family.isWorking ? .working : opened.isEmpty ? .plain : .unread
    }

    // MARK: - What there is

    /// Whether the row has to ask for it, as its first line does while it works.
    private var hasWork: Bool {
        thread.jobCount + thread.agentCount > 0
            && !(style == .working && family.worker.id == thread.id)
    }

    /// What waits in it, or for a coordinator in any of its threads.
    private var entries: [Attention.Entry] {
        (board.desk.attention?.entries ?? []).filter {
            family.contains($0.threadID) || $0.coordinator?.threadID == family.id
        }
        .sorted(by: Attention.Entry.comesBefore)
    }

    private var queue: [QueuedMessage]? {
        thread.hasQueue ? board.news.queues[thread.id]?.queue : []
    }

    private var work: [ActiveWork] {
        thread.jobCount + thread.agentCount > 0 ? board.news.work[thread.id] ?? [] : []
    }

    private var appointments: [ThreadNews.Appointment] {
        board.news.appointments[thread.id] ?? []
    }

    /// The threads it started, and those they did: what goes on first.
    private var threads: [ThreadSummary] {
        family.everyone.dropFirst().sorted {
            ($0.state, $1.attentionAt, $0.id) < ($1.state, $0.attentionAt, $1.id)
        }
    }

    private func segments(_ entries: [Attention.Entry]) -> [PartsControl.Piece] {
        // Until what runs was read, its number is known at least.
        let jobs = work.isEmpty ? thread.jobCount : work.part(.jobs).flatMap(\.items).count
        let agents = work.isEmpty ? thread.agentCount : work.part(.agents).flatMap(\.items).count
        return [
            .init(part: .decisions, count: entries.count),
            .init(part: .queue, count: queue?.count),
            .init(part: .jobs, count: jobs + appointments.count),
            .init(part: .threads, count: family.count + agents),
        ].filter { $0.count != 0 }
    }

    // MARK: - One of them

    @ViewBuilder
    private func part(_ part: ActivePart, _ entries: [Attention.Entry]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            switch part {
            case .decisions: ForEach(entries) { EntryLine(entry: $0) }
            case .queue:
                if let pending = board.news.queues[thread.id] {
                    ForEach(pending.queue ?? []) { QueuedLine(message: $0, pending: pending) }
                    if let failure = pending.failure { FailureLine(text: failure) }
                }
            case .jobs:
                ForEach(work.part(.jobs)) { work in
                    ForEach(work.items) { JobLine(item: $0, work: work, threadID: thread.id) }
                }
                ForEach(appointments) { AppointmentLine(appointment: $0) }
                if let failure = board.news.stopFailures[thread.id] { FailureLine(text: failure) }
            case .threads:
                ForEach(threads) { SubthreadLine(thread: $0) }
                ForEach(work.part(.agents)) { work in
                    ForEach(work.items) { JobLine(item: $0, work: work, threadID: thread.id) }
                }
            }
        }
    }
}

// MARK: - The lines

/// One thing below a row: a sign, what it is, and what can be done with it.
private struct PartLine<Trailing: View>: View {
    let symbol: String
    var shade = Shade.softWords
    let text: String
    var detail: String?
    var open: (() -> Void)?
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            if let open {
                Button(action: open) { words.contentShape(.rect) }.buttonStyle(.borderless)
            } else {
                words
            }
            trailing.layoutPriority(1)
        }
        .font(.subheadline)
        .frame(minHeight: RowSize.least)
    }

    private var words: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(shade.inRow).frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(text).foregroundStyle(Shade.words.inRow).lineLimit(2)
                if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(minHeight: RowSize.least)
    }
}

private struct PartButton: View {
    let title: String
    var role: ButtonRole?
    let action: () -> Void

    var body: some View {
        Button(title, role: role, action: action).modifier(PartButtonLook())
    }
}

private struct PartButtonLook: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .modifier(Narrow(most: 132))
            .frame(minHeight: RowSize.least)
    }
}

/// As wide as a view would like to be, up to a limit.
private struct Narrow: ViewModifier {
    let most: Double

    func body(content: Content) -> some View { Fit(most: most) { content } }

    private struct Fit: Layout {
        let most: Double

        func sizeThatFits(
            proposal: ProposedViewSize, subviews: Subviews, cache: inout Void
        ) -> CGSize {
            subviews.first?.sizeThatFits(offer(proposal, subviews)) ?? .zero
        }

        func placeSubviews(
            in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void
        ) {
            subviews.first?.place(at: bounds.origin, proposal: offer(proposal, subviews))
        }

        private func offer(_ proposal: ProposedViewSize, _ subviews: Subviews) -> ProposedViewSize {
            let ideal = subviews.first?.sizeThatFits(.unspecified).width ?? 0
            return ProposedViewSize(width: min(ideal, most), height: proposal.height)
        }
    }
}

/// Something that waits for the person, with the suggested answer.
private struct EntryLine: View {
    @Environment(AppModel.self) private var model
    @Environment(\.threadLinks) private var links
    let entry: Attention.Entry

    var body: some View {
        PartLine(
            symbol: entry.kind.symbol, shade: entry.kind.shade, text: entry.short ?? entry.text,
            open: { if let thread = model.board.thread(entry.threadID) { links?.open(thread) } }
        ) {
            if entry.actsFromMenu {
                Menu(entry.mainChoice?.title ?? "Answer") {
                    ForEach(answers) { choice in
                        Button(choice.title, systemImage: choice.symbol) { give(choice) }
                    }
                }
                .modifier(PartButtonLook())
            } else if let choice = entry.mainChoice, case .answer = choice.effect {
                PartButton(title: choice.short ?? choice.title) { give(choice) }
                    .accessibilityHint("Suggested")
            }
        }
    }

    private var answers: [AttentionChoice] {
        entry.choices.filter { if case .answer = $0.effect { true } else { false } }
    }

    private func give(_ choice: AttentionChoice) {
        guard case .answer(let answer) = choice.effect else { return }
        Task { await model.board.answer(answer, to: entry, saying: choice.receipt) }
    }
}

private struct QueuedLine: View {
    let message: QueuedMessage
    let pending: Pending

    var body: some View {
        PartLine(
            symbol: message.reason.symbol, shade: message.isBad ? .alarming : .softWords,
            text: message.text ?? message.title, detail: message.caption()
        ) {
            if message.canSend {
                PartButton(title: "Send now") { Task { await pending.sendNow(message) } }
            }
        }
    }
}

private struct JobLine: View {
    @Environment(AppModel.self) private var model
    let item: ActiveWork.Item
    let work: ActiveWork
    let threadID: String

    var body: some View {
        PartLine(symbol: work.symbol, text: item.title ?? work.title, detail: item.detail) {
            HStack(spacing: 8) {
                if let start = item.start {
                    Text(start.span(until: max(start, model.board.time)))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                if let id = item.stopId {
                    let isStopping = model.board.news.stopping.contains(id)
                    PartButton(title: isStopping ? "Stopping…" : "Stop", role: .destructive) {
                        Task { await model.board.news.stop(id, of: threadID) }
                    }
                    .disabled(isStopping)
                    .accessibilityLabel("Stop \(item.title ?? work.title)")
                }
            }
        }
    }
}

private struct AppointmentLine: View {
    @Environment(AppModel.self) private var model
    let appointment: ThreadNews.Appointment

    var body: some View {
        PartLine(symbol: "clock", text: appointment.name.nonEmpty ?? "Automation") {
            Text(appointment.date.appointment(from: model.board.time)).foregroundStyle(.secondary)
        }
    }
}

private struct SubthreadLine: View {
    @Environment(AppModel.self) private var model
    @Environment(\.threadLinks) private var links
    let thread: ThreadSummary

    var body: some View {
        PartLine(symbol: symbol, shade: shade, text: thread.title, open: { links?.open(thread) }) {
            Text(words).foregroundStyle(.secondary)
        }
    }

    private var symbol: String {
        switch thread.state {
        case .needsYou: Attention.Entry.Kind.question.symbol
        case .failed: Attention.Entry.Kind.failed.symbol
        case .running: "circle.dotted"
        case .unread: "circle.fill"
        case .idle: "circle"
        }
    }

    private var shade: Shade {
        switch thread.state {
        case .needsYou: .asking
        case .failed: .alarming
        case .running: .going
        case .unread: .suggestion
        case .idle: .softWords
        }
    }

    private var words: String {
        switch thread.state {
        case .running: thread.since.span(until: max(thread.since, model.board.time))
        case .needsYou, .failed: thread.state.label
        case .unread, .idle:
            thread.attentionAt.moment(from: model.board.time).capitalizedFirst
        }
    }
}

private struct FailureLine: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote)
            .foregroundStyle(Shade.alarming.inRow)
            .padding(.vertical, 6)
    }
}

extension ThreadFamily {
    /// Its first thread and all below it.
    var everyone: [ThreadSummary] { [thread] + members.flatMap(\.everyone) }
}
