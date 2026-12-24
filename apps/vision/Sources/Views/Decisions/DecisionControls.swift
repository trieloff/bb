import SwiftUI

/// What there is to do about an entry, other than about a card, which has a row
/// for each of its items.
struct DecisionControls: View {
    let board: ThreadBoard
    let entry: DecisionInbox.Entry
    let open: (DecisionInbox.Subject) -> Void
    let present: (DecisionRequest) -> Void

    private var threadID: String { entry.subject.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch entry {
            case .failure:
                HStack(spacing: 8) {
                    DecisionButton("Retry", "arrow.clockwise", board, .retry(threadID))
                    DecisionButton("Dismiss", nil, board, .dismissFailure(of: threadID))
                }
            case .inquiry(let inquiry):
                InquiryQuestions(
                    questions: inquiry.questions, isBusy: board.deciding[threadID] != nil,
                    present: present
                ) {
                    await board.decide(.answer(inquiry, with: $0))
                }
            case .approval:
                Button("Review", systemImage: "arrow.up.forward") { open(entry.subject) }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.bordered)
            case .stalled:
                DecisionButton("Continue", "play.fill", board, .resume(threadID))
            case .card, .unread:
                EmptyView()
            }
            DecisionFailure(board: board, threadID: threadID)
        }
        .labelStyle(.titleAndIcon)
        .sizesDecisions()
    }
}

/// What a swipe or a menu does about an entry as a whole.
struct DecisionActions {
    let board: ThreadBoard
    let entry: DecisionInbox.Entry

    var snooze: some View {
        button("Snooze", "alarm", .snooze(entry.subject))
    }

    /// Puts it out of the way for good, where it doesn't take an answer.
    @ViewBuilder var finish: some View {
        switch entry {
        case .card: button("Clear card", "trash", .clearCard(of: entry.subject.id))
        case .stalled, .unread: button("Mark read", "envelope.open", .markRead([entry.subject.id]))
        case .failure, .inquiry, .approval: EmptyView()
        }
    }

    private func button(
        _ title: LocalizedStringKey, _ symbol: String, _ call: DecisionCall
    ) -> some View {
        Button(title, systemImage: symbol) { Task { await board.decide(call) } }
    }
}

extension View {
    /// Swipes and a menu for an entry's row.
    func offersDecisionActions(
        _ actions: DecisionActions, open: @escaping (DecisionInbox.Subject) -> Void
    ) -> some View {
        modifier(ActionsModifier(actions: actions, open: open))
    }
}

private struct ActionsModifier: ViewModifier {
    let actions: DecisionActions
    let open: (DecisionInbox.Subject) -> Void

    private var isCard: Bool { if case .card = actions.entry { true } else { false } }

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .trailing) {
                if isCard { actions.finish.tint(.red) }
                actions.snooze.tint(.indigo)
            }
            // Reads a turn off, as in Mail.
            .swipeActions(edge: .leading) { if !isCard { actions.finish.tint(.blue) } }
            .contextMenu {
                Button("Open thread", systemImage: "arrow.up.forward") {
                    open(actions.entry.subject)
                }
                actions.snooze
                actions.finish
            }
    }
}

/// Makes one call, and shows that it's under way.
private struct DecisionButton: View {
    let title: LocalizedStringKey
    let symbol: String?
    let board: ThreadBoard
    let call: DecisionCall

    init(
        _ title: LocalizedStringKey, _ symbol: String?, _ board: ThreadBoard, _ call: DecisionCall
    ) {
        (self.title, self.symbol, self.board, self.call) = (title, symbol, board, call)
    }

    var body: some View {
        Button {
            Task { await board.decide(call) }
        } label: {
            HStack(spacing: 6) {
                if board.deciding[call.threadID] == call.part {
                    ProgressView().controlSize(.mini)
                } else if let symbol {
                    Image(systemName: symbol).imageScale(.small)
                }
                Text(title)
            }
            .font(.subheadline.weight(.medium))
        }
        .buttonStyle(.bordered)
        .disabled(board.deciding[call.threadID] != nil)
    }
}

/// Turns read off all at once: those with a last word, or those without.
struct ReadAllButton: View {
    let title: LocalizedStringKey
    let board: ThreadBoard
    let threadIDs: [String]

    var body: some View {
        Button(title) { Task { await board.decide(.markRead(threadIDs)) } }
    }
}

/// The turns there's nothing to say about.
struct QuietTurns: View {
    let board: ThreadBoard
    let turns: [DecisionInbox.Quiet]

    var body: some View {
        HStack {
            Text(
                turns.count == 1
                    ? "1 turn ended with nothing for you."
                    : "\(turns.count) turns ended with nothing for you."
            )
            .foregroundStyle(.secondary)
            Spacer()
            ReadAllButton(title: "Mark read", board: board, threadIDs: turns.map(\.threadId))
                .buttonStyle(.borderless)
        }
        .font(.subheadline)
    }
}
