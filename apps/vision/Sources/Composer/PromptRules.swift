import Foundation

/// What bb's own code is asked, put together from the server's answers as they
/// came.
struct PromptQuestion: Sendable {
    struct Value: Sendable {
        fileprivate let json: String

        /// JSON as it is; nil if there's none.
        static func raw(_ json: String?) -> Value { Value(json: json ?? "null") }

        static func of(_ value: some Encodable) -> Value {
            let data = try? JSONEncoder().encode(value)
            return Value(json: data.map { String(decoding: $0, as: UTF8.self) } ?? "null")
        }
    }

    let json: String

    init(_ values: KeyValuePairs<String, Value>) {
        json = "{" + values.map { "\"\($0.key)\":\($0.value.json)" }.joined(separator: ",") + "}"
    }
}

/// One thing to choose from.
struct PromptOption: Decodable, Equatable, Identifiable, Sendable {
    let id, title: String
    let detail: String?
    let isDisabled: Bool
}

/// Who answers a message and how, and what else there is to choose.
struct PromptOptions: Decodable, Equatable, Sendable {
    /// A way to begin a message.
    struct Action: Decodable, Equatable, Sendable {
        enum Kind: String, Decodable, Sendable { case skills, plan, goal }
        let kind: Kind
        let text: String
        let isCommand: Bool
    }

    let providerId: String?
    let providers: [PromptOption]
    let model: String?
    let models, moreModels: [PromptOption]
    let effort: String?
    let efforts: [PromptOption]
    let mode: String?
    let modes: [PromptOption]
    let tier: String?
    let tiers: [PromptOption]
    /// Why there are no models to choose from.
    let problem: String?
    /// Whether the agent runs wherever it wants to.
    let choosesPlace: Bool
    /// Whether the server has to be asked for more about the model.
    let needsDetail: Bool
    /// What a command begins with.
    let triggers: [String]
    let actions: [Action]
    /// What goes along with a message, as JSON.
    let selection: String?

    var modelTitle: String? { (models + moreModels).first { $0.id == model }?.title ?? model }
}

/// What the person chose instead of what the thread or its project has.
struct PromptChoices: Encodable, Equatable, Sendable {
    var providerId: String?
    var model: String?
    var reasoningLevel: String?
    var permissionMode: String?
    var serviceTier: String?
}

/// What could go where the cursor is.
struct PromptSuggestions: Equatable, Sendable {
    struct Item: Decodable, Equatable, Identifiable, Sendable {
        let id, title: String
        /// Where in the title the letters are that were found, in UTF-16.
        var marks: [[Int]] = []
        let detail: String?
        /// The name of one of bb's icons.
        let icon: String
        /// What stands for it in the message.
        let text: String
        /// What it is, as bb's JSON.
        let resource: String
        /// Whether that's all there is to say.
        let submits: Bool
        /// Whether it's a thread that looks after a project, and isn't archived.
        var isCoordinator = false
        var isArchived = false

        /// Nil if it's no thread.
        var threadID: String? { about.flatMap { $0.kind == "thread" ? $0.threadId : nil } }

        /// Nil if it's no project.
        var projectID: String? { about.flatMap { $0.kind == "project" ? $0.projectId : nil } }

        private struct Resource: Decodable { let kind, threadId, projectId: String? }

        private var about: Resource? {
            try? JSONDecoder().decode(Resource.self, from: Data(resource.utf8))
        }

        var marked: [Range<String.Index>] {
            marks.compactMap { mark in
                guard mark.count == 2, mark[0] <= mark[1] else { return nil }
                return Range(NSRange(location: mark[0], length: mark[1] - mark[0]), in: title)
            }
        }
    }

    struct Answer: Decodable, Equatable, Sendable {
        let groups: [Group]
        /// Whether there's something, but not good enough to show before all is in.
        let isLate: Bool
    }

    struct Group: Decodable, Equatable, Sendable {
        let title: String
        let items: [Item]

        /// One may go on below another, under the same title.
        var id: String { "\(title)\n\(items.first?.id ?? "")" }
    }

    var groups: [Group]
    /// What to say while there's nothing to suggest.
    var note: String?
    /// The one the keyboard would take.
    var current: Item.ID?
    /// The word they are for, if they are for one.
    var about: SuggestionMatch.Found?
    /// Whether nothing more can come for that word.
    var isAll = true

    var items: [Item] { groups.flatMap(\.items) }
}

/// Where a new thread would run, and what else there is to choose.
struct PromptPlaces: Decodable, Equatable, Sendable {
    let place: String?
    let places: [PromptOption]
    let machine: String?
    let machines: [PromptOption]
    let worktree: String?
    let worktrees: [PromptOption]
    let hasBranch: Bool
    /// For the server to start it in, as JSON.
    let environment: String?
}

/// bb's own rules for its message box, from packages/vision-timeline.
extension TimelineEngine {
    private static let shared = Task.detached { try TimelineEngine() }

    /// One for all boxes. It keeps the threads there are to mention.
    static func forPrompts() async throws -> TimelineEngine { try await shared.value }

    func options(_ question: PromptQuestion) throws -> PromptOptions {
        try answer("describeOptions", question)
    }

    func places(_ question: PromptQuestion) throws -> PromptPlaces {
        try answer("describePlaces", question)
    }

    func mentions(_ question: PromptQuestion) throws -> PromptSuggestions.Answer {
        try answer("suggestMentions", question)
    }

    /// What else to ask the server and its plugins, as they don't know what to do with
    /// several words or a mistake.
    func looserWords(_ question: PromptQuestion) throws -> [String] {
        try answer("askLooser", question)
    }

    func commands(_ question: PromptQuestion) throws -> PromptSuggestions.Answer {
        try answer("suggestCommands", question)
    }

    /// Nil if there's nothing to send.
    func sendBody(_ question: PromptQuestion) throws -> String? {
        try words("sendBody", question.json)
    }

    func createBody(_ question: PromptQuestion) throws -> String? {
        try words("createBody", question.json)
    }

    /// For a thread that looks for what the search didn't find.
    func agentSearchBody(_ question: PromptQuestion) throws -> String? {
        try words("agentSearchBody", question.json)
    }

    /// A draft that couldn't be sent, with what was written since below it.
    func merge(_ unsent: String, with current: String) throws -> String? {
        try words("mergeUnsent", unsent, current)
    }

    /// The drafts of earlier messages, the latest first.
    func history(_ json: String) throws -> [String] {
        try JSONDecoder().decode(
            [String].self, from: Data((words("describeHistory", json) ?? "[]").utf8))
    }

    func learnThreads(of server: String, _ bootstrap: String) throws {
        try call("learnThreads", server, bootstrap, on: code)
    }

    func learnArchived(of server: String, _ threads: String) throws {
        try call("learnArchived", server, threads, on: code)
    }

    func answer<Answer: Decodable>(
        _ function: String, _ question: PromptQuestion
    ) throws -> Answer {
        try JSONDecoder().decode(
            Answer.self, from: Data((words(function, question.json) ?? "").utf8))
    }

    private func words(_ function: String, _ arguments: String...) throws -> String? {
        let value =
            arguments.count == 1
            ? try call(function, arguments[0], on: code)
            : try call(function, arguments[0], arguments[1], on: code)
        return value.isString ? value.toString() : nil
    }
}
