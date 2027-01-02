import Accessibility
import Foundation
import Observation
import UIKit

/// What waits for the person, and their answers on the way to the server.
///
/// An answer is held for a few seconds, in which it can be taken back. A server
/// with the queue holds it itself, so that it goes out even if the app is gone.
/// For an older one the app does.
@MainActor
@Observable
final class AttentionDesk {
    typealias Send = @MainActor (ThreadBoard.Request) async throws -> Data

    /// An answer that can still be taken back.
    struct Undoable: Equatable, Sendable {
        let entryID: Attention.Entry.ID
        /// What was done, in a few words: "Teal sent".
        let text: String
        fileprivate let number: Int
    }

    struct Failure: Equatable, Sendable {
        let entryID: Attention.Entry.ID
        let reason: String
    }

    /// Without what was just answered. Nil until it was read.
    private(set) var attention: Attention? {
        didSet {
            kinds = Attention.firstKinds(of: (attention?.entries ?? []).sorted(by: Attention.Entry.comesBefore))
        }
    }
    /// The first thing that waits in each thread.
    private(set) var kinds: [String: Attention.Entry.Kind] = [:]
    private(set) var undoable: Undoable?
    /// What was ticked off. Its thread's card still has it as open, for as long as the answer can
    /// be taken back and until the card is read again.
    private(set) var ticks: [Attention.Entry] = []
    /// Under which names the server holds them, also once a later answer is the one to take back.
    @ObservationIgnored private var heldTicks: [Attention.Entry.ID: String] = [:]
    /// Ticks that are being taken off. The last the person did about each is what counts.
    @ObservationIgnored private var takingOff: [Attention.Entry.ID: TakingOff] = [:]
    /// Why the last answer didn't go out, or couldn't be taken back.
    var failure: Failure?

    /// Whether the server can put off one thing on a card, and not only its thread.
    var canPutOff: Bool { attention?.later != nil }

    /// How long an answer can be taken back. The server counts for itself.
    @ObservationIgnored var holdTime: Duration = .seconds(AttentionAnswer.holdTime)
    /// Tells VoiceOver of a question that comes in, wherever in the app someone is.
    @ObservationIgnored var announce: (String) -> Void = { words in
        var words = AttributedString(words)
        words.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(words).post()
    }
    @ObservationIgnored private var arrivals = Arrivals()
    /// Sends a request to the server the desk is at.
    @ObservationIgnored private var send: Send?
    /// As it was read, with what was answered since.
    @ObservationIgnored private var latest: Attention?
    /// Entries that were answered, until a read shows what became of them.
    @ObservationIgnored private var answered: [Attention.Entry.ID: Progress] = [:]
    @ObservationIgnored private var holds: [Int: Hold] = [:]
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var count = 0

    private enum Progress {
        case underWay
        case arrived(ContinuousClock.Instant)
    }

    private struct TakingOff {
        let entry: Attention.Entry
        /// False once the person ticked it again meanwhile.
        var isWanted = true
        /// Goes on once the answer has arrived or won't, and is told which.
        var arrival: CheckedContinuation<Bool, Never>?
    }

    /// What came of taking off a tick.
    enum TakenOff {
        case off
        /// The server has let go of it, so it has to be done the other way round.
        case isOut
        /// It's still ticked, or another attempt sees to it.
        case stands
        /// It's off, but the person ticked it again meanwhile.
        case again
    }

    /// One answer on its way.
    private struct Hold {
        let entryID: Attention.Entry.ID
        /// What it answers. The server leaves that out as soon as it has the answer.
        let entry: Attention.Entry?
        let isTick: Bool
        /// For a server with the queue: under which name it has the answer.
        var answerID: String?
        /// For one without: what to send when the time is over.
        var request: ThreadBoard.Request?
        var isTakenBack = false
        /// A tick that came once more while it was being taken back.
        var isTickedAgain = false
    }

    init() {
        // What the app itself holds can't wait for it to come back.
        Task { [weak self] in
            let leaving = NotificationCenter.default.notifications(
                named: UIApplication.didEnterBackgroundNotification
            ).map { _ in () }
            for await _ in leaving {
                guard let self else { return }
                if self.isHolding { await self.release() }
            }
        }
    }

    private var isHolding: Bool {
        undoable.map { holds[$0.number]?.request != nil } ?? false
    }

    func attach(_ send: Send?) {
        self.send = send
        expiry?.cancel()
        attention = nil
        arrivals = Arrivals()
        latest = nil
        ticks = []
        heldTicks = [:]
        let left = takingOff.values
        takingOff = [:]
        for one in left { one.arrival?.resume(returning: false) }
        undoable = nil
        failure = nil
        answered = [:]
        holds = [:]
    }

    // MARK: - Reading

    /// Takes in what the server had waiting at `time`, when it was asked.
    func receive(_ attention: Attention?, asOf time: ContinuousClock.Instant) {
        // A read that began before an answer arrived still has the question.
        answered = answered.filter {
            if case .arrived(let arrival) = $0.value { arrival > time } else { true }
        }
        latest = attention
        let waiting = Set(((attention?.entries ?? []) + (attention?.elsewhere ?? [])).map(\.id))
        // One that waits again isn't done after all.
        if ticks.contains(where: { answered[$0.id] == nil && waiting.contains($0.id) }) {
            ticks.removeAll { answered[$0.id] == nil && waiting.contains($0.id) }
        }
        show()
        if let attention, let news = arrivals.news(in: attention) { announce(news) }
    }

    private func show() {
        let shown = latest?.settling(Set(answered.keys))
        if shown != attention { attention = shown }
    }

    // MARK: - Answering

    /// Gives an answer that can be taken back for a few seconds. `request` is
    /// what does the same on a server without the queue.
    @discardableResult
    func answer(
        _ answer: AttentionAnswer, saying text: String, without request: ThreadBoard.Request? = nil
    ) async -> Bool {
        guard let send, answered[answer.entryID] == nil else { return false }
        // At once, or a second press would get past while the last answer goes out.
        answered[answer.entryID] = .underWay
        let entry = entry(answer.entryID)
        let isTick = answer.action == .done
        if isTick, let entry { ticks.append(entry) }
        // Only the last answer can be taken back.
        await release()
        // Nobody has heard of it yet.
        if takingOff[answer.entryID]?.isWanted == true {
            answered[answer.entryID] = nil
            show()
            hasArrived(answer.entryID, false)
            return false
        }
        count += 1
        let number = count
        failure = nil
        holds[number] = Hold(
            entryID: answer.entryID, entry: entry, isTick: isTick, request: request)
        undoable = Undoable(entryID: answer.entryID, text: text, number: number)
        show()
        expire(number)
        guard request == nil else { return true }
        do {
            let data = try await send(ThreadBoard.rpc("answerQueue", answer))
            let receipt = try PluginAnswer.result(AttentionReceipt.self, data)
            guard receipt.ok else {
                giveUp(number, because: receipt.reason ?? "The server refused it.")
                return false
            }
            holds[number]?.answerID = receipt.answerId
            if isTick { heldTicks[answer.entryID] = receipt.answerId }
            answered[answer.entryID] = .arrived(.now)
            hasArrived(answer.entryID, true)
            if holds[number]?.isTakenBack == true { return await !takeBack(number) }
            return true
        } catch {
            giveUp(number, because: error.localizedDescription)
            return false
        }
    }

    private func entry(_ id: Attention.Entry.ID) -> Attention.Entry? {
        latest.flatMap { ($0.entries + $0.elsewhere).first { $0.id == id } }
    }

    /// What waits on a thread's card, as the queue has it: then its answer goes the queue's way.
    func waiting(_ itemID: String, on threadID: String) -> Attention.Entry? {
        attention.flatMap { ($0.entries + $0.elsewhere).first { $0.isItem(itemID, on: threadID) } }
    }

    func ticked(_ itemID: String, on threadID: String) -> Attention.Entry? {
        ticks.last { $0.isItem(itemID, on: threadID) }
    }

    /// Takes a tick off, though another answer came after it: once the server has it, for one that's
    /// still on its way would only tick it again.
    func takeOff(_ entry: Attention.Entry) async -> TakenOff {
        let id = entry.id
        guard takingOff[id] == nil else {
            takingOff[id]?.isWanted = true
            ticks.removeAll { $0.id == id }
            return .stands
        }
        if let number = holds.first(where: { $0.value.entryID == id && $0.value.isTakenBack })?.key {
            holds[number]?.isTickedAgain = false
            ticks.removeAll { $0.id == id }
            return .stands
        }
        takingOff[id] = TakingOff(entry: entry)
        defer { takingOff[id] = nil }
        failure = nil
        ticks.removeAll { $0.id == id }
        if case .underWay = answered[id] {
            let isThere = await withCheckedContinuation { takingOff[id]?.arrival = $0 }
            guard takingOff[id]?.isWanted == true else { return .stands }
            guard isThere else { return .off }
        }
        guard let send, let answerID = heldTicks[id] else {
            putBack(entry)
            return .isOut
        }
        do {
            let data = try await send(ThreadBoard.rpc("undoAnswer", ["answerId": answerID]))
            guard let isWanted = takingOff[id]?.isWanted else { return .stands }
            heldTicks[id] = nil
            guard DecisionsAnswer.refusal(data) == nil else {
                putBack(entry)
                return isWanted ? .isOut : .stands
            }
            if let undoable, undoable.entryID == id {
                expiry?.cancel()
                holds[undoable.number] = nil
                self.undoable = nil
            }
            answered[id] = nil
            ticks.removeAll { $0.id == id }
            latest = latest?.bringingBack(entry)
            show()
            return isWanted ? .off : .again
        } catch {
            // Nobody knows whether the server still holds it, so the next attempt asks again.
            if takingOff[id]?.isWanted == true { putBack(entry, because: error.localizedDescription) }
            return .stands
        }
    }

    /// Ticks something again that's just being taken off. Answers whether it is.
    func tickAgain(_ itemID: String, on threadID: String) -> Bool {
        if let entry = takingOff.values.first(where: { $0.entry.isItem(itemID, on: threadID) })?.entry {
            takingOff[entry.id]?.isWanted = false
            putBack(entry)
            return true
        }
        for (number, hold) in holds where hold.isTick && hold.isTakenBack {
            guard let entry = hold.entry, entry.isItem(itemID, on: threadID) else { continue }
            holds[number]?.isTickedAgain = true
            putBack(entry)
            return true
        }
        return false
    }

    /// It's ticked after all. What's done about it on its card meanwhile counts more.
    func putBack(_ entry: Attention.Entry, because reason: String? = nil) {
        if !ticks.contains(where: { $0.id == entry.id }) { ticks.append(entry) }
        if let reason { failure = Failure(entryID: entry.id, reason: reason) }
    }

    private func hasArrived(_ id: Attention.Entry.ID, _ isThere: Bool) {
        let arrival = takingOff[id]?.arrival
        takingOff[id]?.arrival = nil
        arrival?.resume(returning: isThere)
    }

    /// The tick is off while the server is asked to reopen it. `putBack` is for when it refuses.
    func reopened(_ id: Attention.Entry.ID) { ticks.removeAll { $0.id == id } }

    private func expire(_ number: Int) {
        expiry?.cancel()
        expiry = Task { [weak self, holdTime] in
            try? await Task.sleep(for: holdTime)
            guard !Task.isCancelled, let self else { return }
            // Or letting go would cancel this, and with it what goes out.
            expiry = nil
            await release()
        }
    }

    /// Lets go of the last answer: it's out, or goes out now.
    func release() async {
        guard let undoable, let hold = holds[undoable.number] else { return }
        expiry?.cancel()
        self.undoable = nil
        guard let request = hold.request, let send else {
            // The server sends it on its own.
            if hold.answerID != nil { holds[undoable.number] = nil }
            return
        }
        holds[undoable.number]?.request = nil
        // It goes out even if the person has just left the app. The system ends an app
        // that takes longer than it may.
        let sending = Task { try await send(request) }
        let time = UIApplication.shared.beginBackgroundTask { sending.cancel() }
        defer { UIApplication.shared.endBackgroundTask(time) }
        do {
            let data = try await sending.value
            if let reason = DecisionsAnswer.refusal(data) {
                giveUp(undoable.number, because: reason)
            } else {
                holds[undoable.number] = nil
                answered[hold.entryID] = .arrived(.now)
                hasArrived(hold.entryID, true)
            }
        } catch {
            let reason = sending.isCancelled ? URLError(.timedOut) : error
            giveUp(undoable.number, because: reason.localizedDescription)
        }
    }

    private func giveUp(_ number: Int, because reason: String) {
        guard let hold = holds.removeValue(forKey: number) else { return }
        if undoable?.number == number { undoable = nil }
        // One taken back that didn't get through is what the person wanted.
        let isUnwanted = hold.isTakenBack && !hold.isTickedAgain || takingOff[hold.entryID]?.isWanted == true
        if !isUnwanted { failure = Failure(entryID: hold.entryID, reason: reason) }
        bringBack(hold)
        hasArrived(hold.entryID, false)
    }

    private func bringBack(_ hold: Hold) {
        answered[hold.entryID] = nil
        heldTicks[hold.entryID] = nil
        ticks.removeAll { $0.id == hold.entryID }
        if let entry = hold.entry { latest = latest?.bringingBack(entry) }
        show()
    }

    func undo() async {
        guard let undoable, let hold = holds[undoable.number] else { return }
        expiry?.cancel()
        self.undoable = nil
        holds[undoable.number]?.isTakenBack = true
        ticks.removeAll { $0.id == hold.entryID }
        if hold.request != nil {
            giveUp(undoable.number, because: "")
        } else if hold.answerID != nil {
            await takeBack(undoable.number)
        }
        // Otherwise the server hasn't said yet that it has the answer.
    }

    @discardableResult
    private func takeBack(_ number: Int) async -> Bool {
        guard let hold = holds[number], let id = hold.answerID, let send else { return false }
        let reason: String?
        do {
            reason = DecisionsAnswer.refusal(try await send(ThreadBoard.rpc("undoAnswer", ["answerId": id])))
            // It's out, so the server has nothing to take back any more.
            if reason != nil, holds[number] != nil { heldTicks[hold.entryID] = nil }
        } catch {
            reason = error.localizedDescription
        }
        // Or the desk is at another server by now.
        guard let isTickedAgain = holds.removeValue(forKey: number)?.isTickedAgain else { return false }
        if let reason {
            if !isTickedAgain { failure = Failure(entryID: hold.entryID, reason: reason) }
            if hold.isTick, let entry = hold.entry { putBack(entry) }
            return false
        }
        bringBack(hold)
        guard isTickedAgain, let entry = hold.entry else { return true }
        return await !answer(entry.act(.done), saying: "Done")
    }
}

extension Attention.Entry {
    fileprivate func isItem(_ itemID: String, on threadID: String) -> Bool {
        self.threadID == threadID && source == .card(itemID: itemID)
    }
}
