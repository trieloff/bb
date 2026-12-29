import Foundation
import Observation

/// When automations start an agent next, in all threads.
@MainActor
@Observable
final class Agenda {
    /// The clock alone means later.
    nonisolated static let symbol = "clock.arrow.trianglehead.2.counterclockwise.rotate.90"

    /// One that only runs a script wants nobody, and isn't here.
    struct Item: Equatable, Identifiable, Sendable {
        let id, name: String
        let date: Date
        /// Nil if it begins a thread of its own.
        var threadID: String?
        var projectName = ""
    }

    /// The next one first.
    private(set) var items: [Item] = []

    @ObservationIgnored private var session: ServerSession?
    @ObservationIgnored private var nextRead = ContinuousClock.now

    /// The answer has every automation there ever was, so it isn't asked for often.
    private static let interval: Duration = .seconds(300)

    func attach(_ session: ServerSession?) {
        self.session = session
        items = []
        nextRead = .now
    }

    /// Has the next read ask the server, whenever the last one was.
    func readSoon() { nextRead = .now }

    /// Only for a view that shows it.
    func read() async {
        guard let session, ContinuousClock.now >= nextRead else { return }
        nextRead = .now + Self.interval
        await session.prepare()
        let call = ThreadBoard.Request(
            method: "POST", path: "plugins/automations/rpc/automations_overview",
            body: Data("null".utf8))
        do {
            let new = try await Self.decoded(ThreadBoard.send(call, session))
            guard session === self.session else { return }
            if new != items { items = new }
        } catch {
            guard session === self.session else { return }
            // One out of reach for a moment still has them, and is asked again soon.
            if (error as? ThreadBoard.RequestFailure)?.isMissing == true {
                items = []
            } else if !(error is DecodingError) {
                nextRead = .now
            }
        }
    }

    @concurrent
    nonisolated private static func decoded(_ data: Data) async throws -> [Item] {
        try items(data)
    }

    private struct Answer: Decodable {
        struct Row: Decodable {
            let automation: Automation
            let project: Project
        }
        struct Project: Decodable { let name: String }
        /// One that couldn't be read has less.
        struct Automation: Decodable {
            struct Execution: Decodable {
                let mode: String
                let targetThreadId: String?
            }
            let id: String
            let name: String?
            let enabled: Bool?
            let nextRunAt: Double?
            let execution: Execution?
            let problem: String?
        }
        let automations: [Row]
    }

    nonisolated static func items(_ data: Data) throws -> [Item] {
        try PluginAnswer.result(Answer.self, data).automations
            .compactMap { row in
                let one = row.automation
                guard one.enabled == true, one.problem == nil, let next = one.nextRunAt,
                    let execution = one.execution, execution.mode == "agent"
                else { return nil }
                return Item(
                    id: one.id, name: one.name ?? "", date: Date(milliseconds: next),
                    threadID: execution.targetThreadId, projectName: row.project.name)
            }
            .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }
}
