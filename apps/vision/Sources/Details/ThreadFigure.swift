import SwiftUI

/// A number that tells how a thread stands, for its row and its header.
struct ThreadFigure: Identifiable, Equatable {
    /// The first matter most where there isn't room for all.
    enum Kind: String { case decisions, forYou, pulls, workers, queue, jobs, due, changes, memory }

    struct Piece: Equatable {
        let text: String
        var shade: Shade?
    }

    let kind: Kind
    var symbol: String?
    var shade = Shade.softWords
    let pieces: [Piece]
    /// What it's a number of.
    let caption: String
    var spoken: String
    /// How the checks of pull requests went.
    var checks: ChecksSign?
    /// Of the only one whose checks run, how far they are.
    var progress: ProgressSign?

    var id: String { kind.rawValue }
}

extension ThreadBoard {
    /// What waits in a thread and in those that belong to it, the most urgent first.
    func waiting(in threadID: String) -> [Attention.Entry] {
        (desk.attention?.entries ?? []).filter { $0.belongs(to: threadID) }
            .sorted(by: Attention.Entry.comesBefore)
    }

    /// What there is to count in a thread. Who shows the thread itself knows some of
    /// it sooner.
    func figures(
        of thread: ThreadSummary, queue: Int? = nil, changes: ThreadFacts.Changes? = nil,
        memory: ContextUsage? = nil
    ) -> [ThreadFigure] {
        let waiting = waiting(in: thread.id)
        return [
            .decisions(waiting.filter { $0.kind != .loose }),
            .forYou(waiting.count { $0.kind == .loose }),
            .pulls(familyPulls(of: thread).map(\.pull)),
            .workers(descendants(of: thread.id).map(\.state), agents: thread.agentCount),
            .queue(queue ?? (thread.hasQueue ? news.queues[thread.id] ?? 0 : 0)),
            .jobs(thread.jobCount),
            news.appointments[thread.id]?.first.map { .due($0.date, from: time) },
            (changes ?? news.changes[thread.id]).flatMap { .magnitude(of: $0) },
            memory.map { .memory($0) },
        ].compactMap(\.self)
    }
}

extension ThreadFigure {
    static func decisions(_ entries: [Attention.Entry]) -> Self? {
        guard let first = entries.first else { return nil }
        return .init(
            kind: .decisions, symbol: first.kind.symbol, shade: first.kind.shade,
            count: entries.count, "open decision", "Decision")
    }

    /// The small things only the person can do.
    static func forYou(_ count: Int) -> Self? {
        guard count > 0 else { return nil }
        let kind = Attention.Entry.Kind.loose
        return .init(
            kind: .forYou, symbol: kind.symbol, shade: kind.shade,
            pieces: [.init(text: count.formatted())], caption: Word.forYou, spoken: Word.forYou(count))
    }

    /// Those that are open, or if there are none, what became of the others.
    static func pulls(_ pulls: [PullRequest]) -> Self? {
        let open = pulls.filter { !$0.isDone }
        let shown = open.isEmpty ? pulls : open
        guard let first = shown.first else { return nil }
        var figure = Self(
            kind: .pulls, symbol: first.sign.symbol, shade: first.sign.shade,
            count: shown.count, (open.isEmpty ? "" : "open ") + "pull request",
            open.isEmpty ? "PR" : "Open PR")
        if let checks = ChecksSign(shown.compactMap(\.checksSign)) {
            figure.checks = checks
            figure.spoken += ", \(checks.spoken)"
            if shown.count == 1, let progress = first.checksProgress {
                figure.progress = progress
                figure.spoken += progress.spoken.map { ", \($0)" } ?? ""
            }
        }
        return figure
    }

    /// Those that need the person, or else those at work, or else all.
    /// - Parameter agents: how many work inside of the thread itself.
    static func workers(_ states: [ThreadSummary.State], agents: Int) -> Self? {
        func figure(_ count: Int, _ symbol: String, _ shade: Shade, _ standing: String = "") -> Self {
            .init(
                kind: .workers, symbol: symbol, shade: shade, pieces: [.init(text: count.formatted())],
                caption: Word.workers, spoken: Word.workers(count) + standing)
        }
        let asking = states.count { $0 == .needsYou }
        if asking > 0 {
            let question = Attention.Entry.Kind.question
            return figure(asking, question.symbol, question.shade, " waiting")
        }
        let symbol = AppTab.work.symbol
        let working = states.count { $0 == .running } + agents
        if working > 0 { return figure(working, symbol, .going, " \(Word.atWork.lowercased())") }
        return states.isEmpty ? nil : figure(states.count, symbol, .softWords)
    }

    static func queue(_ count: Int) -> Self? {
        guard count > 0 else { return nil }
        return .init(
            kind: .queue, symbol: "text.append", shade: .softWords, count: count,
            "queued message", "Queued", several: "Queued")
    }

    static func jobs(_ count: Int) -> Self? {
        guard count > 0 else { return nil }
        return .init(
            kind: .jobs, symbol: "apple.terminal", shade: .softWords, count: count, "job", "Job")
    }

    static func due(_ date: Date, from now: Date) -> Self {
        let text = date.appointment(from: now)
        return .init(
            kind: .due, symbol: Agenda.symbol, pieces: [.init(text: text)], caption: "Next run",
            spoken: text)
    }

    static func changes(_ changes: ThreadFacts.Changes) -> Self? {
        guard changes.files > 0 else { return nil }
        let short = IntegerFormatStyle<Int>().notation(.compactName)
        return .init(
            kind: .changes,
            pieces: [
                .init(text: "+\(changes.insertions.formatted(short))", shade: .pullOpen),
                .init(text: "−\(changes.deletions.formatted(short))", shade: .alarming),
            ],
            caption: "Changes",
            spoken: "\(changes.insertions) lines added, \(changes.deletions) removed")
    }

    /// How big the changes are to the power of ten, for lists: "100K" from 100,000 lines up
    /// to a million.
    static func magnitude(of changes: ThreadFacts.Changes) -> Self? {
        guard changes.files > 0 else { return nil }
        let lines = changes.insertions + changes.deletions
        var power = 1
        while lines / power >= 10 { power *= 10 }
        let isSmall = power == 1
        return .init(
            kind: .changes, symbol: "plusminus",
            pieces: [
                .init(text: isSmall ? "<10" : power.formatted(.number.notation(.compactName)))
            ],
            caption: "Changes",
            spoken: isSmall
                ? "Fewer than 10 lines changed" : "At least \(power.formatted()) lines changed")
    }

    static func memory(_ usage: ContextUsage) -> Self {
        let share = usage.share.formatted(.percent.precision(.fractionLength(0)))
        return .init(
            kind: .memory, symbol: "memorychip",
            pieces: [.init(text: share)], caption: "Memory", spoken: "Memory \(share) full")
    }

    private init(
        kind: Kind, symbol: String, shade: Shade, count: Int, _ name: String, _ caption: String,
        several: String? = nil
    ) {
        self.init(
            kind: kind, symbol: symbol, shade: shade, pieces: [.init(text: count.formatted())],
            caption: count == 1 ? caption : several ?? caption + "s",
            spoken: "\(count) \(name)\(count == 1 ? "" : "s")")
    }
}
