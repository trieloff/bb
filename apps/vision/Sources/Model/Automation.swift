import Foundation

/// One of the Automations plugin's: what writes to a thread, begins one or runs a script at its time.
struct Automation: Equatable, Identifiable, Sendable {
    enum Trigger: Equatable, Sendable {
        case once(Date)
        case schedule(cron: String, timeZone: String)
    }

    enum Outcome: String, Decodable, Sendable { case running, succeeded, failed, skipped }

    /// What's wrong with one that the plugin couldn't read as a whole.
    enum Problem: String, Sendable {
        case lacksPrompt = "missing-agent-prompt"
        case isUnreadable = "invalid-stored-data"
    }

    let id, projectID, name: String
    var isOn = false
    /// Nil for one that can't be read.
    var trigger: Trigger?
    var isScript = false
    /// The thread it writes to; nil if it begins one, or runs a script.
    var threadID: String?
    /// The thread that made it.
    var makerID: String?
    var next: Date?
    var lastRun: Date?
    var outcome: Outcome?
    var error: String?
    var changedAt = Date.distantPast
    var problem: Problem?

    // MARK: - How it stands

    var isRunning: Bool { outcome == .running }
    /// It didn't work the last time, or can't at all.
    var isBroken: Bool { problem != nil || (error != nil && !isRunning) }

    /// Whether it had its one time. The plugin keeps it all the same.
    func isOver(at now: Date) -> Bool {
        guard case .once(let date) = trigger, !isOn, !isRunning, !isBroken else { return false }
        return outcome != nil || date <= now
    }

    /// The plugin turns none on whose only time is past.
    func canTurn(at now: Date) -> Bool {
        guard problem == nil else { return false }
        if case .once(let date) = trigger { return isOn || date > now }
        return trigger != nil
    }

    var canRun: Bool { problem == nil && !isRunning }
}

/// Automations in the order the page has them.
struct AutomationList: Equatable, Sendable {
    /// The latest to fail first.
    private(set) var broken: [Automation] = []
    /// The next one first.
    private(set) var ahead: [Automation] = []
    /// The latest to be paused first.
    private(set) var paused: [Automation] = []
    /// Those that stand still for long. Agents leave hundreds of them.
    private(set) var older: [Automation] = []

    private static let recent: TimeInterval = 7 * 86400

    init(_ all: [Automation], at now: Date) {
        for one in all where !one.isOver(at: now) {
            if one.isRunning || (one.isOn && !one.isBroken) {
                ahead.append(one)
            } else if !one.isOn, one.problem == nil, now.timeIntervalSince(one.changedAt) > Self.recent {
                older.append(one)
            } else if one.isBroken {
                broken.append(one)
            } else {
                paused.append(one)
            }
        }
        func place(_ one: Automation) -> (Int, Date, String) {
            (one.isRunning ? 0 : 1, one.next ?? .distantFuture, one.id)
        }
        ahead.sort { place($0) < place($1) }
        broken.sort { ($0.changedAt, $1.id) > ($1.changedAt, $0.id) }
        paused.sort { ($0.changedAt, $1.id) > ($1.changedAt, $0.id) }
        older.sort { ($0.changedAt, $1.id) > ($1.changedAt, $0.id) }
    }

    var isEmpty: Bool { count == 0 && older.isEmpty }
    /// How many the page shows at first.
    var count: Int { broken.count + ahead.count + paused.count }
    /// When one of them runs next, a broken one that tries again too.
    var next: Date? { (ahead + broken).compactMap(\.next).min() }
}

/// Which automations a thread's page has.
struct AutomationScope: Equatable, Sendable {
    let threadID: String
    /// Those it looks after; nil for an ordinary thread, which has only those that write to it.
    var projectIDs: Set<String>?
    /// The threads of all coordinators, by ID, each with those it works for.
    var coordinators: [String: Set<String>] = [:]
    /// The projects its workers are in, which may be others than its own.
    var workerProjectIDs: Set<String> = []

    /// Where all of them are but those that write to the thread itself, which can be anywhere.
    var places: Set<String> { projectIDs?.union(workerProjectIDs) ?? [] }

    func has(_ one: Automation) -> Bool {
        guard let projectIDs else { return one.threadID == threadID }
        // Whom it writes to says more than who made it.
        for id in [one.threadID, one.makerID].compactMap(\.self) {
            if id == threadID { return true }
            guard let owners = coordinators[id] else { continue }
            return owners.contains(threadID)
        }
        return projectIDs.contains(one.projectID)
    }
}

extension ThreadBoard {
    func automationScope(of thread: ThreadSummary) -> AutomationScope {
        guard let decisions, let own = decisions.coordinators[thread.id] else {
            return AutomationScope(threadID: thread.id)
        }
        let above = Dictionary(threads.map { ($0.id, $0.familyID) }) { first, _ in first }
        var owners: [String: Set<String>] = [:]
        for id in above.keys {
            var found: Set<String> = []
            var seen: Set<String> = []
            var current: String? = id
            while let step = current, seen.insert(step).inserted {
                if decisions.coordinators[step] != nil { found.insert(step) }
                current = above[step] ?? nil
            }
            if !found.isEmpty { owners[id] = found }
        }
        return AutomationScope(
            threadID: thread.id, projectIDs: Set(own.projectIDs ?? []).union([thread.projectID]),
            coordinators: owners,
            workerProjectIDs: Set(
                threads.filter { owners[$0.id]?.contains(thread.id) == true }.map(\.projectID)))
    }
}

// MARK: - The plugin's answers

extension Automation: Decodable {
    private struct Execution: Decodable {
        let mode: String
        let targetThreadId: String?
    }

    private enum Key: String, CodingKey {
        case id, projectId, name, enabled, trigger, execution, createdByThreadId, nextRunAt, lastRunAt
        case lastRunStatus, lastError, updatedAt, problem
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        func date(_ key: Key) throws -> Date? {
            try values.decodeIfPresent(Double.self, forKey: key).map(Date.init(milliseconds:))
        }
        id = try values.decode(String.self, forKey: .id)
        projectID = try values.decodeIfPresent(String.self, forKey: .projectId) ?? ""
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        isOn = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        // One that makes no sense mustn't take the others along.
        trigger = try? values.decodeIfPresent(Trigger.self, forKey: .trigger)
        let execution = try values.decodeIfPresent(Execution.self, forKey: .execution)
        isScript = execution?.mode == "script"
        threadID = execution?.targetThreadId
        makerID = try values.decodeIfPresent(String.self, forKey: .createdByThreadId)
        next = try date(.nextRunAt)
        lastRun = try date(.lastRunAt)
        outcome = try values.decodeIfPresent(String.self, forKey: .lastRunStatus).flatMap(Outcome.init)
        error = try values.decodeIfPresent(String.self, forKey: .lastError)?.nonEmpty
        changedAt = try date(.updatedAt) ?? .distantPast
        problem = try values.decodeIfPresent(String.self, forKey: .problem)
            .map { Problem(rawValue: $0) ?? .isUnreadable }
    }
}

extension Automation.Trigger: Codable {
    private enum Key: String, CodingKey { case triggerType, cron, timezone, runAt }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        if try values.decode(String.self, forKey: .triggerType) == "once" {
            self = .once(Date(milliseconds: try values.decode(Double.self, forKey: .runAt)))
        } else {
            self = .schedule(
                cron: try values.decode(String.self, forKey: .cron),
                timeZone: try values.decode(String.self, forKey: .timezone))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        switch self {
        case .once(let date):
            try values.encode("once", forKey: .triggerType)
            try values.encode(date.milliseconds, forKey: .runAt)
        case .schedule(let cron, let timeZone):
            try values.encode("schedule", forKey: .triggerType)
            try values.encode(cron, forKey: .cron)
            try values.encode(timeZone, forKey: .timezone)
        }
    }
}

/// What only the page of one needs.
struct AutomationText: Decodable, Equatable, Sendable {
    struct Execution: Decodable, Equatable, Sendable {
        let prompt, script: String?
    }
    let execution: Execution?
}

struct AutomationRun: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let threadId: String?
    let status: Automation.Outcome
    let skipReason, error: String?
    let startedAt: Double
    let finishedAt: Double?

    /// Why it didn't come to anything.
    var reason: String? { (error ?? skipReason)?.nonEmpty }
}

struct AutomationRuns: Decodable, Sendable {
    let runs: [AutomationRun]
    let nextCursor: String?
}

// MARK: - The calls

/// What can be done with one.
enum AutomationDeed: Equatable, Sendable {
    case turn(Bool), run, delete
    case change(AutomationChange)
}

/// Only what's new; nil stays as it is.
struct AutomationChange: Encodable, Equatable, Sendable {
    struct Agent: Encodable, Equatable, Sendable { let prompt: String }
    var name: String?
    var trigger: Automation.Trigger?
    var agent: Agent?

    var isEmpty: Bool { self == .init() }
}

enum AutomationCall {
    private struct Input<More: Encodable>: Encodable {
        let projectId, automationId: String
        let more: More

        private enum Key: CodingKey { case projectId, automationId }

        func encode(to encoder: any Encoder) throws {
            var values = encoder.container(keyedBy: Key.self)
            try values.encode(projectId, forKey: .projectId)
            try values.encode(automationId, forKey: .automationId)
            try more.encode(to: encoder)
        }
    }

    private struct Page: Encodable {
        let limit: Int
        let cursor: String?
    }

    static var overview: ThreadBoard.Request { request("overview", String?.none) }
    static func list(in projectID: String) -> ThreadBoard.Request { request("list", ["projectId": projectID]) }
    static func list(writingTo threadID: String) -> ThreadBoard.Request {
        request("list", ["targetThreadId": threadID])
    }
    static func text(of one: Automation) -> ThreadBoard.Request { request("get", of: one) }
    static func runs(of one: Automation, after cursor: String?) -> ThreadBoard.Request {
        request("runs", of: one, Page(limit: 10, cursor: cursor))
    }

    static func request(_ deed: AutomationDeed, _ one: Automation) -> ThreadBoard.Request {
        switch deed {
        case .turn(let isOn): request(isOn ? "resume" : "pause", of: one)
        case .run: request("run", of: one)
        case .delete: request("delete", of: one)
        case .change(let change): request("update", of: one, change)
        }
    }

    private static func request(
        _ method: String, of one: Automation, _ more: some Encodable = [String: String]()
    ) -> ThreadBoard.Request {
        request(method, Input(projectId: one.projectID, automationId: one.id, more: more))
    }

    private static func request(_ method: String, _ input: some Encodable) -> ThreadBoard.Request {
        .init(
            method: "POST", path: "plugins/automations/rpc/automations_\(method)",
            body: try? JSONEncoder().encode(input))
    }
}
