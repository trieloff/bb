import SwiftUI

/// How a thread in Work stands, for its tile and for its row.
@MainActor
struct WorkState {
    let board: ThreadBoard
    let family: ThreadFamily
    /// Those of it that were just read, which stay as they were.
    let opened: Set<String>

    var thread: ThreadSummary { family.thread }

    /// For how long it has worked or waits, or when it last had news.
    var time: String {
        family.isWorking ? workingTime : stop?.time(at: board.time) ?? subject.time(at: board.time)
    }

    var workingTime: String { family.worker.since.howLong(until: max(board.time, .now)) }

    /// Whether its answer is what the person came for.
    var tellsAnswer: Bool { family.isUnread || !opened.isEmpty }
    var tellsStep: Bool { family.isWorking && !tellsAnswer && stop == nil }

    /// The one of the family that's told of.
    var subject: ThreadSummary {
        if tellsAnswer { return family.speaker(insteadOf: opened) }
        return family.isWorking ? family.worker : thread
    }

    /// What it can't go on without.
    var stop: Attention.Entry? {
        board.waiting(in: thread.id).first { $0.kind != .loose && $0.kind != .ready }
    }

    /// Nil while that isn't known.
    var words: String? {
        if let stop { return stop.text }
        guard tellsStep else { return board.news.answer(of: subject) }
        return subject.id == thread.id ? board.news.steps[thread.id] : subject.title
    }

    func spoken(_ words: String?, at place: String, _ more: [String]) -> String {
        ([family.isUnread ? Word.unread : nil, family.isWorking ? Word.working : nil, words?.nonEmpty, place, time]
            + more)
            .compactMap(\.self).joined(separator: ", ")
    }
}
