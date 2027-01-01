import Foundation
import Testing

@testable import BBVision

@MainActor
struct CardCallsTests {
    private typealias Item = DecisionInbox.Card.Item

    private let calls = CardCalls()
    private let card = DecisionInbox.Card(
        subject: .init(id: "t", projectID: "p", projectName: nil, title: "Shop", date: .distantPast), summary: "",
        items: ["l1", "l2"].map { Item(id: $0, kind: .loose, text: "Text of \($0)", state: .open) })

    /// A server that takes its time, one after the other.
    @MainActor
    private final class Server {
        var asked: [DecisionCall] = []
        var refusals: [String] = []
        var isHeld = true
        var reads = 0
        var isSlowToRead = false
    }

    private let server = Server()

    private func act(_ action: DecisionCall.CardAction, _ index: Int) -> Task<Bool, Never> {
        let call = DecisionCall.act(action, on: card.items[index], of: "t")
        return Task { [server] in
            await calls.add(call) {
                server.asked.append(call)
                _ = await soon { !server.isHeld }
                return server.refusals.isEmpty ? nil : server.refusals.removeFirst()
            } read: {
                server.reads += 1
                _ = await soon { !server.isSlowToRead }
            }
        }
    }

    private var states: [Item.State] { card.after(calls.underWay(in: "t"), ticks: []).items.map(\.state) }

    @Test func countsASecondTickDuringTheWait() async {
        let first = act(.done, 0)
        #expect(await soon { states == [.done, .open] })
        let second = act(.done, 1)
        #expect(await soon { states == [.done, .done] }, "It has to wait for the first")
        #expect(server.asked.count == 1 && calls.deciding(in: "t") == nil)
        server.isHeld = false
        #expect(await first.value)
        #expect(await second.value)
        #expect(server.asked.count == 2 && calls.underWay(in: "t").isEmpty)
    }

    /// To read everything again takes much longer than to say it.
    @Test func tellsOfTheSecondTickBeforeTheCardsAreReadAgain() async {
        (server.isHeld, server.isSlowToRead) = (false, true)
        let first = act(.done, 0)
        #expect(await soon { server.reads == 1 })
        let second = act(.done, 1)
        #expect(await soon { server.asked.count == 2 }, "It waits for the reading")
        #expect(states == [.done, .done], "The first one comes off until the card tells of it")
        // A refusal is there as soon as the server has said it.
        server.refusals = ["This card is gone."]
        let undone = act(.reopen, 0)
        #expect(await soon { calls.failures["t"] != nil && states == [.done, .done] })
        server.isSlowToRead = false
        #expect(await first.value)
        #expect(await second.value)
        #expect(await !undone.value)
        #expect(calls.underWay(in: "t").isEmpty && server.reads == 3)
    }

    @Test func takesTheTickOffAndSaysWhyIfTheServerRefuses() async {
        server.refusals = ["This card is gone."]
        let first = act(.done, 0)
        #expect(await soon { states == [.done, .open] })
        let second = act(.done, 1)
        #expect(await soon { states == [.done, .done] })
        server.isHeld = false
        #expect(await !first.value)
        #expect(await second.value)
        #expect(states == [.open, .open], "What was done is for the card to tell once it's read")
        #expect(calls.failures["t"] == "This card is gone.", "The second one took the reason away")
    }

    @Test func goesByWhatWasWantedLast() async {
        let done = act(.done, 0)
        #expect(await soon { states.first == .done })
        let again = act(.done, 0)
        #expect(await !again.value, "It's on its way already")
        let undone = act(.reopen, 0)
        #expect(await soon { states.first == .open })
        server.isHeld = false
        #expect(await done.value)
        #expect(await undone.value)
        #expect(server.asked.map(\.outcome) == [.done, .open])
    }

    @Test func givesAnAnswerOnce() async {
        let question = Item(id: "q", kind: .question, text: "Which?", state: .open)
        let call = DecisionCall.act(.answer("Teal"), on: question, of: "t")
        let first = Task { await calls.add(call) { [server] in _ = await soon { !server.isHeld }; return nil } read: {} }
        #expect(await soon { calls.deciding(in: "t") == "q" })
        #expect(await !calls.add(.act(.answer("Blue"), on: question, of: "t")) { nil } read: {})
        server.isHeld = false
        #expect(await first.value && calls.deciding(in: "t") == nil)
    }

    /// It shows as open while the server is asked to reopen it, and as done if that fails.
    @Test func isTickedAgainIfItCouldNotBeReopened() async {
        server.refusals = ["This card is gone."]
        let ticks = [card.entry(for: card.items[0])]
        let undone = act(.reopen, 0)
        #expect(await soon { card.after(calls.underWay(in: "t"), ticks: ticks).items[0].state == .open && server.asked.count == 1 })
        server.isHeld = false
        #expect(await !undone.value)
        #expect(card.after(calls.underWay(in: "t"), ticks: ticks).items[0].state == .done)
        #expect(calls.failures["t"] == "This card is gone.")
    }

    @Test func takesTicksFromTheInboxForItsOwnThingsOnly() {
        var entry = card.entry(for: card.items[0])
        #expect(card.after([], ticks: [entry]).items.map(\.state) == [.done, .open])
        // A later card counts anew.
        entry = Attention.Entry(
            id: entry.id, kind: .loose, threadID: "t", projectID: "p", title: "Shop", since: .distantPast, text: "Another")
        entry.source = .card(itemID: "l1")
        #expect(card.after([], ticks: [entry]) == card)
    }
}
