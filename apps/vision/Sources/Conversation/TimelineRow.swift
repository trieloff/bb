import Foundation

/// One entry of a conversation, as packages/vision-timeline describes it.
enum TimelineRow: Identifiable, Equatable, Sendable {
    case message(UserMessage)
    case answer(Answer)
    case notice(Notice)
    case mail(Mail)
    case fault(Fault)
    case activity(Activity)
    case run(AgentRun)
    /// Where the person left off, and when.
    case divider(id: String, since: Date)

    var id: String {
        switch self {
        case .message(let row): row.id
        case .answer(let row): row.id
        case .notice(let row): row.id
        case .mail(let row): row.id
        case .fault(let row): row.id
        case .activity(let row): row.id
        case .run(let row): row.id
        case .divider(let id, _): id
        }
    }
}

extension TimelineRow: Decodable {
    private enum Key: CodingKey { case kind, id, startedAt }
    private enum Kind: String, Decodable { case user, answer, notice, mail, fault, activity, run, divider }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        self =
            switch try values.decode(Kind.self, forKey: .kind) {
            case .user: .message(try UserMessage(from: decoder))
            case .answer: .answer(try Answer(from: decoder))
            case .notice: .notice(try Notice(from: decoder))
            case .mail: .mail(try Mail(from: decoder))
            case .fault: .fault(try Fault(from: decoder))
            case .activity: .activity(try Activity(from: decoder))
            case .run: .run(try AgentRun(from: decoder))
            case .divider:
                .divider(
                    id: try values.decode(String.self, forKey: .id),
                    since: Date(milliseconds: try values.decode(Double.self, forKey: .startedAt)))
            }
    }
}

/// What came with a message.
struct TimelineAttachments: Decodable, Equatable, Sendable {
    struct File: Decodable, Hashable, Sendable {
        let path, name: String
        let sizeBytes: Int?

        /// Whether it's a film or a model, which has a tile.
        var isShown: Bool { Showing(path) != .picture }
        /// Whether it's neither that nor a recording, which has a player.
        var isPlain: Bool { !isShown && !Recording.isOne(path) }
    }
    /// Addresses, or paths on the server.
    let images: [String]
    let files: [File]

    var isEmpty: Bool { images.isEmpty && files.isEmpty }
}

/// What the person wrote.
struct UserMessage: Equatable, Sendable {
    let id: String
    let startedAt: Double
    let text: MessageText
    /// Its number in the thread, which links to it name.
    let messageSeq: Int
    /// What the person can edit, with files and threads as the server has them.
    let raw: String
    /// The same with their names, to copy or quote.
    let words: String
    let attachments: TimelineAttachments
    /// What became of it, such as being sent into a running turn.
    let label: String?
    let isPending: Bool
    let isEditable: Bool
}

extension UserMessage: Decodable {
    /// A part of the text that stands for a file, thread or command, in UTF-16.
    struct Mention: Decodable {
        let start, end: Int
        let label: String
    }

    private enum Key: CodingKey {
        case id, startedAt, text, mentions, attachments, label, isPending, isEditable, messageSeq
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        id = try values.decode(String.self, forKey: .id)
        startedAt = try values.decode(Double.self, forKey: .startedAt)
        attachments = try values.decode(TimelineAttachments.self, forKey: .attachments)
        label = try values.decodeIfPresent(String.self, forKey: .label)
        isPending = try values.decode(Bool.self, forKey: .isPending)
        messageSeq = try values.decode(Int.self, forKey: .messageSeq)
        isEditable = try values.decode(Bool.self, forKey: .isEditable)
        raw = try values.decode(String.self, forKey: .text)
        let mentions = try values.decode([Mention].self, forKey: .mentions)
        words = Self.naming(mentions, in: raw) { name, _ in name }
        text = MessageText(Self.linking(mentions, in: raw), keepsBreaks: true)
    }

    /// Has links with the names in place of what they stand for.
    static func linking(_ mentions: [Mention], in text: String) -> String {
        naming(mentions, in: text) { name, words in
            let label = name.replacing(/[\\*_`\[\]<>]/) { "\\" + $0.output }
            return MessageLink(standingFor: words).url.map { "[\(label)](\($0.absoluteString))" } ?? label
        }
    }

    private static func naming(
        _ mentions: [Mention], in text: String, as written: (_ name: String, _ words: String) -> String
    ) -> String {
        let source = Array(text.utf16)
        var named = ""
        var end = 0
        for mention in mentions.sorted(by: { $0.start < $1.start })
        where mention.start >= end && mention.start < mention.end && mention.end <= source.count {
            named += String(decoding: source[end..<mention.start], as: UTF16.self)
            named += written(
                mention.label, String(decoding: source[mention.start..<mention.end], as: UTF16.self))
            end = mention.end
        }
        return named + String(decoding: source[end...], as: UTF16.self)
    }
}

struct Answer: Decodable, Equatable, Sendable {
    let id: String
    let startedAt: Double
    let messageSeq: Int
    /// Where in the thread it ends, for another one to start from there.
    let seqEnd: Int
    let text: MessageText
    /// Those it names and nothing right above it shows.
    var threads: [String]?
    let attachments: TimelineAttachments
    /// Whether the agent is still writing it.
    let isLive: Bool
}

/// A message from another agent, bb or an automation.
struct Notice: Decodable, Equatable, Identifiable, Sendable {
    struct Sender: Decodable, Equatable, Sendable {
        let threadId: String
        /// What it was called then; nil if only the list of threads knows.
        let name: String?
        /// What became of it, as "finished"; nil if it just wrote.
        let did: String?
    }

    enum Sort: String, Decodable, Sendable {
        /// From another thread, an automation or a pull request, with something to read.
        case letter, automation, pull
        /// What the agent wrote to another thread itself.
        case sent
        case snooze, system
    }

    let id: String
    let sort: Sort
    let startedAt: Double
    /// Its number in the thread; nil for what the agent wrote to another itself.
    let messageSeq: Int?
    /// The thread it came from; nil for those of bb and of automations.
    let from: Sender?
    /// The automation it came from; nil if none did, or it doesn't say which.
    let automationId: String?
    let title: TimelineTitle
    let text: MessageText
    /// What it says where a card of the page it's about shows; nil if that's the same.
    var beside: MessageText?
    let attachments: TimelineAttachments
    let isOpen: Bool
}

/// What kept the agent from going on, whether its provider or bb says so.
struct Fault: Decodable, Equatable, Sendable {
    enum Sort: String, Decodable, Sendable { case limit, access, network, provider, refused, length, other }

    let id: String
    let sort: Sort
    let startedAt: Double
    let title: String
    let note: String?
    /// What to run to put it right.
    let command: String?
    /// As it was told.
    let text: String
    /// How often it happened, one right after the other.
    let count: Int
}

/// Several letters, one after the other.
struct Mail: Decodable, Equatable, Sendable {
    let id: String
    let startedAt: Double
    let messages: [Notice]
}

struct TimelineTitle: Decodable, Equatable, Sendable {
    struct Segment: Decodable, Equatable, Sendable {
        enum Accent: String, Decodable, Sendable { case muted, subtle, file }
        let text: String
        let isStrong: Bool
        let isLive: Bool
        let accent: Accent?
        let threadId: String?
    }

    enum Note: Decodable, Equatable, Sendable {
        case text(String, isBad: Bool)
        case since(Date)
        case diff(added: Int, removed: Int)

        private enum Key: CodingKey { case kind, text, isBad, startedAt, added, removed }
        private enum Kind: String, Decodable { case text, since, diff }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: Key.self)
            self =
                switch try values.decode(Kind.self, forKey: .kind) {
                case .text:
                    .text(
                        try values.decode(String.self, forKey: .text),
                        isBad: try values.decode(Bool.self, forKey: .isBad))
                case .since:
                    .since(Date(milliseconds: try values.decode(Double.self, forKey: .startedAt)))
                case .diff:
                    .diff(
                        added: try values.decode(Int.self, forKey: .added),
                        removed: try values.decode(Int.self, forKey: .removed))
                }
        }
    }

    enum Tone: String, Decodable, Sendable { case `default`, summary, warning }

    let segments: [Segment]
    let notes: [Note]
    let tone: Tone
    /// The file it is about.
    let path: String?
    let plain: String

    func with(_ segments: [Segment]) -> TimelineTitle {
        .init(segments: segments, notes: notes, tone: tone, path: path, plain: plain)
    }
}

extension TimelineTitle.Segment {
    func saying(_ text: String) -> Self {
        .init(text: text, isStrong: isStrong, isLive: isLive, accent: accent, threadId: threadId)
    }
}

/// What an agent did besides its calls, such as handing work to another, or a whole
/// turn that's folded.
struct Activity: Decodable, Equatable, Sendable {
    struct Tint: Decodable, Equatable, Sendable { let light, dark: String }
    enum Load: String, Decodable, Sendable { case loading, failed, more, loadingMore }

    let id: String
    let startedAt: Double
    let title: TimelineTitle
    let glyph: String?
    let tint: Tint?
    /// Whether it is done with and can step back.
    let isQuiet: Bool
    let isExpandable: Bool
    let isOpen: Bool
    let isGroup: Bool
    let bodies: [ActivityBody]
    let children: [TimelineRow]
    let load: Load?
}

enum ActivityBody: Equatable, Sendable {
    struct Tool: Decodable, Equatable, Sendable {
        struct Argument: Decodable, Hashable, Sendable { let name, value: String }
        let detail: String?
        let name: String
        let arguments: [Argument]
        let output: String
        let note: String?
    }
    struct Steps: Decodable, Equatable, Sendable {
        struct Step: Decodable, Hashable, Sendable {
            enum Status: String, Decodable, Sendable { case pending, active, completed, failed }
            let text: String
            let status: Status
        }
        let detail, explanation: String?
        let steps: [Step]
    }
    struct Answers: Decodable, Equatable, Sendable {
        struct Item: Decodable, Hashable, Sendable {
            let question: String
            let answer: String?
        }
        let items: [Item]
    }
    struct Agents: Decodable, Equatable, Sendable {
        struct Agent: Decodable, Equatable, Identifiable, Sendable {
            let id: Int
            let label, state: String
            let detail: String?
        }
        struct Phase: Decodable, Equatable, Sendable {
            let title: String
            let agents: [Agent]
        }
        let detail: String?
        let phases: [Phase]
        let error: String?
    }

    case tool(Tool)
    case steps(Steps)
    case answers(Answers)
    case agents(Agents)
    case code(String)
    case markdown(MessageText, isQuiet: Bool)
}

extension ActivityBody: Decodable {
    private enum Key: CodingKey { case kind, text, isQuiet }
    private enum Kind: String, Decodable {
        case tool, steps, answers, agents, code, markdown
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        self =
            switch try values.decode(Kind.self, forKey: .kind) {
            case .tool: .tool(try Tool(from: decoder))
            case .steps: .steps(try Steps(from: decoder))
            case .answers: .answers(try Answers(from: decoder))
            case .agents: .agents(try Agents(from: decoder))
            case .code: .code(try values.decode(String.self, forKey: .text))
            case .markdown:
                .markdown(
                    try values.decode(MessageText.self, forKey: .text),
                    isQuiet: try values.decode(Bool.self, forKey: .isQuiet))
            }
    }
}
