import Foundation

extension ThreadBoard {
    /// One thread and what's done to it.
    struct Change: Sendable {
        let thread: ThreadSummary
        let action: Action
    }

    /// What to say of changes made, and how to take them back; nil if that can't
    /// be done.
    func undoable(_ done: [(change: Change, answer: Data)]) -> Undoable? {
        guard let (change, answer) = done.first else { return nil }
        let archived = done.map { change, answer in
            Self.archivedIDs(answer) ?? [change.thread.id]
        }
        let count = change.action == .archive ? archived.joined().count : done.count
        let what = count == 1 ? "“\(change.thread.title)”" : "\(count) threads"
        let requests = done.flatMap { change, answer in
            Self.requests(toTakeBack: change, answer: answer)
        }
        guard !requests.isEmpty else { return nil }
        let message: String? =
            switch change.action {
            case .archive: "\(decisions == nil ? "Archived" : "Settled") \(what)"
            case .snooze(let until):
                count == 1 ? Self.snoozed(until) : "Snoozed \(what)"
            case .quickSnooze:
                count == 1 ? Self.snoozed(DecisionsAnswer.wakeTime(answer)) : "Snoozed \(what)"
            case .markRead: count == 1 ? "Marked as read" : "Marked \(what) as read"
            case .markUnread: count == 1 ? "Marked as unread" : "Marked \(what) as unread"
            case .pin: "Pinned \(what)"
            case .unpin: "Unpinned \(what)"
            case .move(let parentID): "\(parentID == nil ? "Took out" : "Moved") \(what)"
            default: nil
            }
        return message.map {
            Undoable(message: $0, requests: requests, isInOrder: change.action == .archive)
        }
    }

    private static func snoozed(_ until: Date?) -> String {
        until.map { "Snoozed until \($0.wakeTime(from: .now))" } ?? "Snoozed"
    }

    private static func requests(toTakeBack change: Change, answer: Data) -> [Request] {
        let id = change.thread.id
        return switch change.action {
        case .archive:
            // Children first, as the web app does.
            (archivedIDs(answer) ?? [id]).reversed().map { request(.unarchive, threadID: $0) }
        case .snooze, .quickSnooze: [request(.wake, threadID: id)]
        case .markRead: [request(.markUnread, threadID: id)]
        case .markUnread: [request(.markRead, threadID: id)]
        case .pin: [request(.unpin, threadID: id)]
        case .unpin: [request(.pin, threadID: id)]
        case .move: [request(.move(under: change.thread.parentID), threadID: id)]
        default: []
        }
    }
}
