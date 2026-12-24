import Foundation

extension DecisionInbox {
    /// Any one of the things that wait.
    enum Entry: Equatable, Identifiable, Sendable {
        case failure(Failure)
        case inquiry(Inquiry)
        case approval(Approval)
        case card(Card)
        case stalled(Turn)
        case unread(Turn)

        var subject: Subject {
            switch self {
            case .failure(let failure): failure.subject
            case .inquiry(let inquiry): inquiry.subject
            case .approval(let approval): approval.subject
            case .card(let card): card.subject
            case .stalled(let turn), .unread(let turn): turn.subject
            }
        }

        /// A thread may wait with more than one.
        var id: String {
            switch self {
            case .failure: "failure/\(subject.id)"
            case .inquiry(let inquiry): "inquiry/\(inquiry.id)"
            case .approval: "approval/\(subject.id)"
            case .card: "card/\(subject.id)"
            case .stalled: "stalled/\(subject.id)"
            case .unread: "unread/\(subject.id)"
            }
        }

        /// What it's about, for where there's no room for all of it.
        var gist: String {
            switch self {
            case .failure(let failure): failure.account
            case .inquiry(let inquiry): inquiry.questions.first?.prompt ?? ""
            case .approval(let approval): approval.detail ?? "Waiting for your approval."
            case .card(let card):
                card.items.first { $0.state == .open && $0.kind == .question }?.text ?? card.summary
            case .stalled(let turn), .unread(let turn): turn.excerpt
            }
        }

        /// How much there is to it, if more than the gist says.
        var outline: String? {
            switch self {
            case .inquiry(let inquiry) where inquiry.questions.count > 1:
                "\(inquiry.questions.count) questions"
            case .card(let card) where !card.outline.isEmpty: card.outline
            default: nil
            }
        }
    }

    struct Group: Equatable, Identifiable, Sendable {
        enum Kind: String, Sendable { case failed, questions, cards, stalled, unread }
        let kind: Kind
        let entries: [Entry]
        var id: Kind { kind }

        var title: String {
            switch kind {
            case .failed: "Failed"
            case .questions: "Questions"
            case .cards: "Decision cards"
            case .stalled: "Stalled mid-turn"
            case .unread: "Unread"
            }
        }
    }

    /// The most urgent first.
    var groups: [Group] {
        [
            Group(kind: .failed, entries: failures.map(Entry.failure)),
            Group(
                kind: .questions,
                entries: inquiries.map(Entry.inquiry) + approvals.map(Entry.approval)),
            Group(kind: .cards, entries: cards.map(Entry.card)),
            Group(kind: .stalled, entries: stalled.map(Entry.stalled)),
            Group(kind: .unread, entries: unread.map(Entry.unread)),
        ].filter { !$0.entries.isEmpty }
    }

    var entries: [Entry] { groups.flatMap(\.entries) }

    /// Where to go on from an entry: to itself while it waits, then to the next
    /// one that did when it was last there.
    static func successor(
        of id: Entry.ID?, in entries: [Entry.ID], before: [Entry.ID]
    ) -> Entry.ID? {
        guard let id, let place = before.firstIndex(of: id) else { return entries.first }
        let waiting = Set(entries)
        return before[place...].first(where: waiting.contains) ?? entries.last
    }
}

extension DecisionInbox.Failure {
    /// What went wrong, and for whom.
    var account: String {
        [
            parentTitle.map { "Worker of \($0)." }, detail,
            isArchived ? "It was archived after it failed." : nil,
        ].compactMap { $0 }.joined(separator: " ")
    }
}
