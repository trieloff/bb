import Foundation

/// What a thread's agent has going besides its answers: its to-do list, its
/// workflows, or what runs in the background.
struct ActiveWork: Decodable, Equatable, Identifiable, Sendable {
    enum Kind: String, Decodable, Sendable { case todos, workflow, agent, command, script, mixed }

    enum Section: Sendable {
        case todos, workflows, jobs, agents
    }

    /// Where it's shown: a to-do list with what the agent is at, and the others
    /// as signs in the message box.
    enum Part: Sendable { case todos, jobs, agents }

    struct Item: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let title, detail: String?
        let notes: [String]
        let startedAt: Double?
        /// What the server knows it by, if it can be stopped.
        let stopId: String?
        /// Whether its title is the command itself.
        let isCommand: Bool
        /// The file on the thread's machine that has what it prints.
        let outputPath: String?
        let bodies: [ActivityBody]

        var start: Date? { startedAt.map(Date.init(milliseconds:)) }
    }

    struct Progress: Decodable, Equatable, Sendable { let done, total: Int }

    let kind: Kind
    let title: String
    /// The short of it, such as "3/7 complete".
    let label: String
    /// How far a to-do list is.
    var progress: Progress?
    let items: [Item]

    var id: Section {
        switch kind {
        case .todos: .todos
        case .workflow: .workflows
        case .command, .script, .mixed: .jobs
        case .agent: .agents
        }
    }

    var part: Part {
        switch id {
        case .todos: .todos
        case .workflows, .jobs: .jobs
        case .agents: .agents
        }
    }

    var symbol: String {
        switch kind {
        case .todos: "checklist"
        case .workflow: "flowchart"
        case .agent: "person.badge.plus"
        case .command: "apple.terminal"
        case .script: "chevron.left.forwardslash.chevron.right"
        case .mixed: "apple.terminal"
        }
    }
}

extension [ActiveWork] {
    func part(_ part: ActiveWork.Part) -> [ActiveWork] { filter { $0.part == part } }
}

extension [ThreadSummary] {
    /// Those that a thread started and that are at work or wait for an answer,
    /// the waiting ones first.
    func atWork(for threadID: String) -> [ThreadSummary] {
        filter { $0.familyID == threadID && [.needsYou, .running].contains($0.state) }
            .sorted { ($0.state, $1.attentionAt) < ($1.state, $0.attentionAt) }
    }
}
