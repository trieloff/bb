import Foundation

/// What a thread's agent has going besides its answers: its to-do list, its
/// workflows, or what runs in the background.
struct ActiveWork: Decodable, Equatable, Identifiable, Sendable {
    enum Kind: String, Decodable, Sendable { case todos, workflow, agent, command, script, mixed }

    /// Its place above the message box.
    enum Section: String, Identifiable, Sendable {
        case todos, workflows, background
        /// The threads this one started, which the list of threads knows.
        case children
        /// Not work, but what the agent keeps in mind for it.
        case context
        var id: Self { self }
    }

    struct Item: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let title, detail: String?
        let notes: [String]
        let startedAt: Double?
        /// What the server knows it by, if it can be stopped.
        let stopId: String?
        let bodies: [ActivityBody]

        var start: Date? { startedAt.map(Date.init(milliseconds:)) }
    }

    let kind: Kind
    let title: String
    /// The short of it, such as "3/7 complete".
    let label: String
    let items: [Item]

    var id: Section {
        switch kind {
        case .todos: .todos
        case .workflow: .workflows
        case .agent, .command, .script, .mixed: .background
        }
    }

    var symbol: String {
        switch kind {
        case .todos: "checklist"
        case .workflow: "point.3.connected.trianglepath.dotted"
        case .agent: "person.badge.plus"
        case .command: "terminal"
        case .script: "chevron.left.forwardslash.chevron.right"
        case .mixed: "gearshape.2"
        }
    }
}

extension [ThreadSummary] {
    /// Those that a thread started and that are at work or wait for an answer,
    /// the waiting ones first.
    func atWork(for threadID: String) -> [ThreadSummary] {
        filter { $0.familyID == threadID && [.needsYou, .running].contains($0.state) }
            .sorted { ($0.state, $1.attentionAt) < ($1.state, $0.attentionAt) }
    }
}
