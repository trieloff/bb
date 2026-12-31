import Foundation
import Observation

/// What the person does on the cards of threads, until the server has done it. Each card has its
/// own line, one after the other, so a second tick counts while the first is still on its way.
@MainActor
@Observable
final class CardCalls {
    private(set) var underWay: [String: [DecisionCall]] = [:]
    /// Why something wasn't done, by thread, until the person does the next thing there.
    private(set) var failures: [String: String] = [:]
    @ObservationIgnored private var last: [String: Task<Bool, Never>] = [:]
    /// Another server's calls have nothing to say any more.
    @ObservationIgnored private var round = 0

    func clear() {
        round += 1
        (underWay, failures, last) = ([:], [:], [:])
    }

    /// The part of a card the rest of it waits for. For a tick nothing has to.
    func deciding(in threadID: String) -> String? { underWay[threadID]?.first { !$0.isTick }?.part }

    /// Answers whether it was done.
    /// - Parameter carryOut: answers why not, once the card is as the server has it.
    func add(_ call: DecisionCall, carryOut: @escaping @MainActor () async -> String?) async -> Bool {
        let id = call.threadID
        // Another tap on the same thing does nothing, but a tick can be taken off again.
        if let before = underWay[id]?.last(where: { $0.part == call.part }), before == call || !call.isTick {
            return false
        }
        underWay[id, default: []].append(call)
        failures[id] = nil
        let round = round
        let turn = Task { [before = last[id]] in
            _ = await before?.value
            guard round == self.round else { return false }
            let reason = await carryOut()
            guard round == self.round else { return false }
            underWay[id]?.removeFirst()
            if underWay[id]?.isEmpty == true { (underWay[id], last[id]) = (nil, nil) }
            if let reason { failures[id] = reason }
            return reason == nil
        }
        last[id] = turn
        return await turn.value
    }
}

extension DecisionInbox.Card {
    /// As the person has it by now: with what they did that the server doesn't tell of yet.
    /// - Parameter ticks: what was ticked off as in the Inbox, where it can be taken back for a moment.
    func after(_ calls: [DecisionCall], ticks: [Attention.Entry]) -> Self {
        let own = ticks.filter { $0.threadID == subject.id }
        guard !calls.isEmpty || !own.isEmpty else { return self }
        return Self(
            subject: subject, summary: summary, summaryLinks: summaryLinks,
            items: items.map { item in
                guard item.kind == .loose else { return item }
                var item = item
                // Another card may have the same ids.
                if item.state == .open,
                    own.contains(where: { $0.source == .card(itemID: item.id) && $0.text == item.text })
                {
                    item.state = .done
                }
                if let state = calls.last(where: { $0.part == item.id })?.outcome { item.state = state }
                return item
            })
    }
}
