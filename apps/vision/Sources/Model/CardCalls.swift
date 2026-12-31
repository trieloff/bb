import Foundation
import Observation

/// What the person does on the cards of threads, until the cards tell of it. Each card has its own
/// line in which the server hears of it, so a second tick counts while the first is on its way.
@MainActor
@Observable
final class CardCalls {
    private struct Step {
        let number: Int
        let call: DecisionCall
    }

    private var steps: [String: [Step]] = [:]
    /// Why something wasn't done, by thread, until the person does the next thing there.
    private(set) var failures: [String: String] = [:]
    @ObservationIgnored private var asking: [String: Task<String?, Never>] = [:]
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var count = 0
    /// Another server's calls have nothing to say any more.
    @ObservationIgnored private var round = 0

    func clear() {
        round += 1
        (steps, failures, asking, reading) = ([:], [:], [:], nil)
    }

    func underWay(in threadID: String) -> [DecisionCall] { steps[threadID]?.map(\.call) ?? [] }

    /// The part of a card the rest of it waits for. For a tick nothing has to.
    func deciding(in threadID: String) -> String? { underWay(in: threadID).first { !$0.isTick }?.part }

    /// Answers whether it was done.
    /// - Parameters:
    ///   - ask: has the server do it, and answers why it didn't.
    ///   - read: has the cards be as the server has them.
    func add(
        _ call: DecisionCall, ask: @escaping @MainActor () async -> String?,
        read: @escaping @MainActor () async -> Void
    ) async -> Bool {
        let id = call.threadID
        // Another tap on the same thing does nothing, but a tick can be taken off again.
        if let before = underWay(in: id).last(where: { $0.part == call.part }), before == call || !call.isTick {
            return false
        }
        count += 1
        let (number, round) = (count, round)
        steps[id, default: []].append(Step(number: number, call: call))
        failures[id] = nil
        let turn = Task { [before = asking[id]] in
            _ = await before?.value
            return round == self.round ? await ask() : nil
        }
        asking[id] = turn
        let reason = await turn.value
        guard round == self.round else { return false }
        // Then the card is as it was, and what comes after it doesn't wait for the reading.
        if let reason {
            failures[id] = reason
            forget(number, in: id)
        }
        // One after the other, too: of two at once, the older could come in last.
        let look = Task { [before = reading] in
            await before?.value
            if round == self.round { await read() }
        }
        reading = look
        await look.value
        if round == self.round { forget(number, in: id) }
        return reason == nil
    }

    private func forget(_ number: Int, in threadID: String) {
        steps[threadID]?.removeAll { $0.number == number }
        if steps[threadID]?.isEmpty == true { (steps[threadID], asking[threadID]) = (nil, nil) }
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
