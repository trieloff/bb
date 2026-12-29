import Observation
import SwiftUI

/// Has an agent look for what the search didn't find, in a thread without a project.
@MainActor
@Observable
final class AgentSearch {
    static let symbol = "sparkle.magnifyingglass"

    private(set) var isStarting = false
    /// What it couldn't begin to look for last, and why.
    private(set) var problem: (query: Searcher.Query, reason: String)?
    @ObservationIgnored private let server: PromptServer

    init(server: PromptServer) { self.server = server }

    /// Starts the thread. Nil if that failed, or if one is just being started.
    func start(for query: Searcher.Query) async -> ThreadReference? {
        struct Begun: Decodable { let id, projectId: String }
        guard !isStarting else { return nil }
        isStarting = true
        problem = nil
        defer { isStarting = false }
        do {
            guard let body = try await body(for: query) else {
                problem = (query, "No agent keeps to the permission you chose.")
                return nil
            }
            let thread = try JSONDecoder().decode(Begun.self, from: try await server.post("threads", body))
            return ThreadReference(profileID: server.id, threadID: thread.id, projectID: thread.projectId)
        } catch is NoAgent {
            problem = (query, "There's no agent to ask.")
            return nil
        } catch {
            problem = (query, Searcher.words(for: error))
            return nil
        }
    }

    private struct NoAgent: Error {}

    /// Nil if the agent could only run with more permission than the person last chose.
    private func body(for query: Searcher.Query) async throws -> String? {
        struct Usual: Codable { let providerId, model, permissionMode: String? }
        let project = ThreadReference.personalProjectID
        // Has the permission, and is "null" before the first thread. Without it nothing starts.
        async let last = server.text("projects/\(project)/default-execution-options")
        async let next = server.perhaps("projects/\(project)/new-thread-execution")
        let before = try await JSONDecoder().decode(Usual?.self, from: Data(last.utf8))
        // An older server only says what was used last.
        let usual = try await next.map { try JSONDecoder().decode(Usual.self, from: Data($0.utf8)) } ?? before
        let defaults = Usual(
            providerId: usual?.providerId, model: usual?.model, permissionMode: before?.permissionMode)
        let offered = try await server.text(
            "system/execution-options",
            ["providerId": usual?.providerId, "selectedModel": usual?.model, "projectId": project],
            age: .seconds(60))
        let engine = try await TimelineEngine.forPrompts()
        let options = try await engine.options(
            PromptQuestion([
                "options": .raw(offered), "providerId": .of(usual?.providerId),
                "defaults": .of(defaults), "chosen": .of(PromptChoices()),
                "isPermissionFixed": .of(false), "allowsTiers": .of(false), "isNew": .of(true),
            ]))
        guard let provider = options.providerId, let execution = options.selection else { throw NoAgent() }
        // Without the skill it still has the commands to look with.
        let commands = await server.perhaps(
            "projects/\(project)/commands", ["provider": provider], age: .seconds(60))
        return try await engine.agentSearchBody(
            PromptQuestion([
                "words": .of(query.text), "limits": .of(query.limits), "providerId": .of(provider),
                "execution": .raw(execution), "permissionMode": .of(before?.permissionMode),
                "efforts": .of(options.efforts.map(\.id)),
                "triggers": .of(options.triggers), "commands": .raw(Self.list(commands)),
            ]))
    }

    private static func list(_ answer: String?) -> String {
        let value = answer.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) }
        guard let commands = (value as? [String: Any])?["commands"],
            let data = try? JSONSerialization.data(withJSONObject: commands)
        else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }
}

extension Searcher.Query {
    /// What it's narrowed down to, in words an agent understands.
    var limits: [String] {
        let scope: String? =
            switch scope {
            case .open: "among open threads"
            case .snoozed: "among snoozed threads"
            case .settled: "among settled threads"
            case .all, .unread, .project: nil
            }
        return tokens.map { token in
            switch token {
            case .project(let id, let name): "in the project “\(name)” (\(id))"
            case .coordinator(let id, let name): "in the thread “\(name)” (\(id)) and those it started"
            case .week: "at what's from this week"
            case .unread: "among unread threads"
            case .topic(_, let name, _): "at what's about “\(name)”"
            }
        } + [scope].compactMap(\.self)
    }
}

extension WebShell {
    /// Has an agent look, and opens its thread unless the person went elsewhere meanwhile.
    func ask(for query: Searcher.Query, in places: AppPlaces) async {
        let before = places.thread
        guard let thread = await agentSearch.start(for: query) else { return }
        if places.tab == .search, places.thread == before, places.page == nil { places.open(thread) }
        if profile.id == model.activeProfileID { await model.board.refreshAll() }
    }
}

/// Below what was found: the way to have an agent look for more.
struct AgentSearchRow: View {
    let search: AgentSearch
    let query: Searcher.Query
    let onAsk: () -> Void

    var body: some View {
        Section {
            Button(action: onAsk) {
                Label {
                    HStack(spacing: 8) {
                        Text("Ask an agent")
                        Spacer(minLength: 0)
                        if search.isStarting { ProgressView().controlSize(.small) }
                    }
                } icon: {
                    Image(systemName: AgentSearch.symbol).foregroundStyle(.tint)
                }
                .contentShape(.rect)
            }
            #if targetEnvironment(macCatalyst)
                .buttonStyle(.plain)
            #endif
            .foregroundStyle(.primary)
            .disabled(search.isStarting)
            .accessibilityValue(search.isStarting ? "Starting" : "")
            .accessibilityHint("Starts a thread that looks for it")
        } footer: {
            if let problem = search.problem, problem.query == query { Text(problem.reason) }
        }
        .selectionDisabled()
        .onChange(of: search.problem?.reason) { _, reason in
            if let reason { AccessibilityNotification.Announcement(reason).post() }
        }
    }
}
