import Foundation

/// What an agent did between two things it said.
struct AgentRun: Decodable, Equatable, Sendable {
    struct Picture: Decodable, Equatable, Sendable { let id, path: String }

    let id: String
    let startedAt: Double
    /// Whether there may be more to come.
    let isLive: Bool
    let calls: [AgentCall]
    /// What it looked at or made.
    let pictures: [Picture]

    /// Whether what it came to is worth seeing first.
    var endsWithLook: Bool { calls.last?.hasLook == true }
}

/// A command, an edit, a search or whatever else an agent called.
struct AgentCall: Decodable, Equatable, Identifiable, Sendable {
    enum State: String, Decodable, Sendable { case running, waiting, done, failed, stopped }

    let id: String
    /// In one line. That of a command is the command.
    let title: String
    let isCommand: Bool
    /// What there is to say of it without its content, such as a file's whole path.
    let detail: String?
    let glyph: String
    /// What kind of program or tool it is, if that's known: "branch" for git.
    var sign: String?
    let tint: Activity.Tint?
    let state: State
    /// How it ended if not well, such as "Exit 1".
    let note: String?
    let startedAt: Double
    let endedAt: Double?
    let added, removed: Int
    let hasContent: Bool
    /// Whether what it did will most likely show instead of its output.
    var hasLook: Bool?
    /// Those it has bb connect share.
    let ports: [Int]
    /// Another one if its content changed.
    let version: String

    /// Nil if it's too short to tell, or not over yet.
    var length: Duration? {
        guard let endedAt, endedAt - startedAt >= 5000 else { return nil }
        return .milliseconds(endedAt - startedAt)
    }
}

/// What a call is about, and what the agent thought before it.
struct CallContent: Equatable, Sendable {
    /// Nil if there's only what it printed.
    var look: CallLook?
    let body: CallBody?
    let thoughts: [String]
    /// What still has to be loaded for it.
    let requests: [TimelineEngine.Request]
}

extension CallContent: Decodable {
    private enum Key: CodingKey { case look, body, thoughts, requests }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        // One that can't be read leaves the output to see.
        look = try? values.decodeIfPresent(CallLook.self, forKey: .look)
        body = try values.decodeIfPresent(CallBody.self, forKey: .body)
        thoughts = try values.decode([String].self, forKey: .thoughts)
        requests = try values.decode([TimelineEngine.Request].self, forKey: .requests)
    }
}

enum CallBody: Equatable, Sendable {
    struct Command: Decodable, Equatable, Sendable {
        let command, output: String
        let note: String?
    }
    struct Diff: Decodable, Equatable, Sendable {
        let diff: String
        let stderr: String?
    }

    case command(Command)
    case diff(Diff)
    case text(String)
    case tool(ActivityBody.Tool)
    case steps(ActivityBody.Steps)
}

extension CallBody: Decodable {
    private enum Key: CodingKey { case kind, text }
    private enum Kind: String, Decodable { case command, diff, text, tool, steps }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        self =
            switch try values.decode(Kind.self, forKey: .kind) {
            case .command: .command(try .init(from: decoder))
            case .diff: .diff(try .init(from: decoder))
            case .text: .text(try values.decode(String.self, forKey: .text))
            case .tool: .tool(try .init(from: decoder))
            case .steps: .steps(try .init(from: decoder))
            }
    }
}
