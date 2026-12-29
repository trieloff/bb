import Foundation
import JavaScriptCore

/// Runs bb's own code for conversations, built from packages/vision-timeline:
/// what follows from the server's changes, and how to say what agents did.
/// So the app shows the same as the web app, in the same words.
actor TimelineEngine {
    struct Failure: Error { let message: String }

    enum Outcome: String {
        case applied, ignored
        /// Something is missing in between: the whole has to be read again.
        case refetch
        /// What there is to know of the thread itself changed.
        case thread
    }

    /// What's asked of the server for an opened entry.
    struct Request: Decodable, Equatable, Sendable {
        let rowId: String
        /// How long to wait before it, after it failed.
        let delayMs: Int?
        let query: [String: String]
    }

    struct Working: Decodable, Equatable, Sendable {
        let label: String
        let details: String?
        private let startedAt: Double?

        var start: Date? { startedAt.map(Date.init(milliseconds:)) }
    }

    /// Where a message is.
    struct Place: Decodable, Equatable, Sendable {
        /// The entry it's in; nil if it isn't among those here.
        let rowId: String?
        /// Whether it may be among the ones before.
        let isOlder: Bool
    }

    /// How full the agent's context is, if that's known.
    struct Context: Decodable, Sendable {
        let usage: ContextUsage?
    }

    /// What changed since the last one.
    struct Update: Decodable, Sendable {
        /// Nil if the entries are the same, and in the same order.
        let order: [String]?
        let rows: [TimelineRow]
        let working: Working?
        let hasOlder: Bool
        /// Whether there's more that is new than the entries here.
        var isNewAbove: Bool?
        /// Nil if it's the same as before.
        var work: [ActiveWork]?
        /// Nil if it's the same as before as well.
        var context: Context?
        let requests: [Request]
    }

    /// What there is to know of the thread besides its entries.
    struct ThreadState: Codable, Equatable, Sendable {
        var id: String
        var status: String
        var displayStatus: String
        var hasPendingInteraction: Bool
        var updatedAt: Double
        /// Since when it runs or rests.
        var statusChangedAt: Double?
        var lastReadAt: Double?
        var latestAttentionAt: Double
    }

    private let context: JSContext
    let code: JSValue
    private let timeline: JSValue

    /// A new one, made away from the main thread: reading bb's code takes longer than a frame.
    @concurrent
    static func fresh() async throws -> TimelineEngine { try TimelineEngine() }

    init() throws {
        guard let url = Bundle.main.url(forResource: "timeline", withExtension: "js"),
            let context = JSContext()
        else { throw Failure(message: "The app's timeline code is missing") }
        context.evaluateScript(try String(contentsOf: url, encoding: .utf8))
        guard let code = context.objectForKeyedSubscript("BBTimeline"),
            let timeline = code.invokeMethod("createTimeline", withArguments: []),
            timeline.isObject
        else { throw Failure(message: context.exception?.toString() ?? "No timeline") }
        self.context = context
        self.code = code
        self.timeline = timeline
    }

    /// Takes what the server answered.
    func receive(_ json: String) throws -> Outcome { try outcome("receive", json) }

    /// Takes a message of the live connection.
    func hear(_ json: String) throws -> Outcome { try outcome("hear", json) }

    private func outcome(_ function: String, _ json: String) throws -> Outcome {
        try Outcome(rawValue: call(function, json).toString()) ?? .refetch
    }

    func setThread(_ state: ThreadState) throws {
        try call("setThread", String(decoding: JSONEncoder().encode(state), as: UTF8.self))
    }

    /// The person comes back to it. What's new counts from there again.
    func visit() throws { try call("visit") }

    /// Finds a message by its number, and opens what it's folded into.
    func reveal(_ message: Int) throws -> Place {
        let place = try call("reveal", message).toString() ?? ""
        return try JSONDecoder().decode(Place.self, from: Data(place.utf8))
    }

    /// What to send the server for a sent message to say something else, and for
    /// the agent to go on from there.
    func editSent(_ rowID: String, to text: String) throws -> String? {
        let edit = try call("editSent", rowID, text, UUID().uuidString.lowercased())
        return edit.isString ? edit.toString() : nil
    }

    /// The version of what's here, for the server to send only what changed.
    func tag() throws -> String? { try string("tag") }

    /// What to ask for the entries before the oldest here.
    func olderQuery() throws -> String? { try string("olderQuery") }

    func prepend(_ json: String, for query: String) throws { try call("prepend", query, json) }
    func recover() throws { try call("recover") }
    func release() throws { try call("release") }

    /// What to ask of the thread's events, to learn which plugins sent messages in the
    /// person's name; nil if that's known of all that are here.
    func originsQuery() throws -> [String: String]? {
        try string("originsQuery").flatMap { try JSONDecoder().decode([String: String].self, from: Data($0.utf8)) }
    }

    func addOrigins(_ json: String) throws { try call("addOrigins", json) }

    func setOpen(_ rowID: String, _ isOpen: Bool) throws { try call("setOpen", rowID, isOpen) }
    func addDetail(_ rowID: String, _ json: String) throws { try call("addDetail", rowID, json) }
    func failDetail(_ rowID: String) throws { try call("failDetail", rowID) }
    func loadDetail(_ rowID: String) throws { try call("loadDetail", rowID) }

    /// What a call is about, as far as it's here. All of it may have to be loaded.
    func call(_ id: String, isWhole: Bool) throws -> CallContent? {
        let json = try call("call", id, isWhole).toString() ?? "null"
        return try JSONDecoder().decode(CallContent?.self, from: Data(json.utf8))
    }

    func render() throws -> Update {
        let json = try call("render").toString() ?? ""
        return try JSONDecoder().decode(Update.self, from: Data(json.utf8))
    }

    /// What agents wait for, from the server's list.
    func asks(_ json: String) throws -> [ThreadAsk] {
        let asks = try call("describeRequests", json, on: code).toString() ?? ""
        return try JSONDecoder().decode([ThreadAsk].self, from: Data(asks.utf8))
    }

    /// What a thread does right now, from the end of its timeline.
    func step(_ json: String) throws -> String? {
        let step = try call("describeStep", json, on: code)
        return step.isString ? step.toString() : nil
    }

    /// Where the last pictures of a thread are, the latest first, from the same.
    func pictures(_ json: String) throws -> [String] {
        let pictures = try call("describePictures", json, on: code).toString() ?? ""
        return try JSONDecoder().decode([String].self, from: Data(pictures.utf8))
    }

    /// The same of a part of its timeline, however many there are.
    func pictures(_ json: String, most: Int) throws -> [String] {
        let pictures = try call("describePictures", json, most, on: code).toString() ?? ""
        return try JSONDecoder().decode([String].self, from: Data(pictures.utf8))
    }

    /// The messages still to be sent, from the server's list.
    func queue(_ json: String, status: String) throws -> [QueuedMessage] {
        let queue = try call("describeQueue", json, status, on: code).toString() ?? ""
        return try JSONDecoder().decode([QueuedMessage].self, from: Data(queue.utf8))
    }

    /// What to send the server for a queued message to say something else. It
    /// keeps its files, and the mentions that are still in it.
    func editing(_ id: String, in json: String, to text: String) throws -> String? {
        let edit = try call("editQueued", json, id, text, on: code)
        return edit.isString ? edit.toString() : nil
    }

    /// The names of what a page needs of bb's theme.
    func pageTokens() throws -> String { try call("pageTokens", on: code).toString() ?? "[]" }

    /// A page an agent wrote, made ready for a frame of its own.
    func pageDocument(_ html: String, base: String, look: String) throws -> String {
        try call("pageDocument", html, base, look, PageFont.css, on: code).toString() ?? ""
    }

    /// The message that dresses it.
    func pageTheme(_ look: String) throws -> String {
        try call("pageTheme", look, on: code).toString() ?? "null"
    }

    private func string(_ function: String) throws -> String? {
        let value = try call(function)
        return value.isString ? value.toString() : nil
    }

    @discardableResult
    func call(
        _ function: String, _ arguments: Any..., on object: JSValue? = nil
    ) throws -> JSValue {
        context.exception = nil
        let value = (object ?? timeline).invokeMethod(function, withArguments: arguments)
        if let exception = context.exception {
            throw Failure(message: exception.toString() ?? function)
        }
        guard let value else { throw Failure(message: function) }
        return value
    }
}
