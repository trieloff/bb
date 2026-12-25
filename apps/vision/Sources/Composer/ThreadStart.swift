import Foundation
import Observation

/// Where a new thread is to run: its project, and the place, machine and branch
/// for that.
@MainActor
@Observable
final class ThreadStart {
    struct Project: Equatable, Identifiable { let id, name: String }

    /// What the person chose, as bb's code wants it.
    private struct Chosen: Encodable, Equatable {
        var place, hostId, branch, environmentId: String?
    }

    private(set) var projects: [Project] = []
    private(set) var projectID: String?
    private(set) var places: PromptPlaces?
    /// Whether the server couldn't be asked.
    private(set) var hasFailed = false
    var branch: String? { chosen.branch }
    private var chosen = Chosen()
    /// Whether the agent chooses the place itself.
    @ObservationIgnored private var isWithoutPlace = false

    /// What else depends on it is to be asked for again.
    @ObservationIgnored var onChange: (() async -> Void)?
    @ObservationIgnored private let server: PromptServer
    @ObservationIgnored private var bootstrap: String?
    @ObservationIgnored private var reads = 0

    private static let projectKey = "newThreadProject"

    init(server: PromptServer) { self.server = server }

    var isReady: Bool { places?.environment != nil }

    /// Begins anew: with that project, or the one used last.
    func open(_ project: String?) async {
        if let project, project != projectID { chosen = Chosen() }
        await read(project)
    }

    /// Goes on with a project that wasn't there before, if there is one now.
    func meetNew() async {
        let known = Set(projects.map(\.id))
        await read(nil, age: .zero)
        if let new = projects.first(where: { !known.contains($0.id) }) { choose(project: new.id) }
    }

    private func read(_ wanted: String?, age: Duration = .seconds(10)) async {
        guard let bootstrap = await server.perhaps("sidebar-bootstrap", age: age),
            let list = try? JSONDecoder().decode(List.self, from: Data(bootstrap.utf8))
        else {
            hasFailed = projects.isEmpty
            return
        }
        hasFailed = false
        self.bootstrap = bootstrap
        projects = list.projects.map { Project(id: $0.id, name: $0.name) }
        let known = Set(projects.map(\.id)).union([ThreadReference.personalProjectID])
        let last = UserDefaults.standard.string(forKey: Self.projectKey)
        projectID =
            [wanted, projectID, last].compactMap(\.self).first(where: known.contains)
            ?? projects.first?.id ?? ThreadReference.personalProjectID
        await describe()
        await onChange?()
    }

    private struct List: Decodable {
        struct Project: Decodable { let id, name: String }
        let projects: [Project]
    }

    func choose(project id: String) {
        guard id != projectID else { return }
        projectID = id
        UserDefaults.standard.set(id, forKey: Self.projectKey)
        chosen = Chosen()
        change()
    }

    func choose(place id: String) {
        chosen = Chosen(place: id, hostId: chosen.hostId)
        change()
    }

    func choose(machine id: String) {
        chosen.hostId = id
        chosen.branch = nil
        change()
    }

    func choose(worktree id: String) {
        chosen.environmentId = id
        change()
    }

    func leavePlace(toAgent isLeft: Bool) async {
        guard isLeft != isWithoutPlace else { return }
        isWithoutPlace = isLeft
        await describe()
    }

    /// Nil is the project's own.
    func choose(branch: String?) {
        chosen.branch = branch
        change()
    }

    private func change() {
        Task {
            await describe()
            await onChange?()
        }
    }

    private func describe() async {
        guard let projectID, let bootstrap else { return }
        reads += 1
        let read = reads
        async let settings = server.settings()
        async let hosts = server.perhaps("hosts", age: .seconds(10))
        async let providers = server.perhaps(
            "system/environment-providers", ["projectId": projectID], age: .seconds(10))
        let answers = await (settings, hosts, Self.list(providers))
        guard read == reads, let engine = try? await TimelineEngine.forPrompts() else { return }
        let places = try? await engine.places(
            .init([
                "projectId": .of(projectID), "bootstrap": .raw(bootstrap),
                "providers": .raw(answers.2 ?? "[]"), "hosts": .raw(answers.1 ?? "[]"),
                "primaryHostId": .of(answers.0?.primaryHostId), "isWithoutPlace": .of(isWithoutPlace),
                "chosen": .of(chosen),
            ]))
        guard read == reads, let places else { return }
        self.places = places
    }

    private nonisolated static func list(_ answer: String?) -> String? {
        guard let answer,
            let value = try? JSONSerialization.jsonObject(with: Data(answer.utf8))
        else { return nil }
        let list = (value as? [String: Any])?["providers"] ?? value
        return (try? JSONSerialization.data(withJSONObject: list))
            .map { String(decoding: $0, as: UTF8.self) }
    }

    /// The branches with these words in them, the most recent first.
    func branches(_ query: String) async -> [String] {
        struct Answer: Decodable { let branches: [String] }
        guard let projectID, let machine = places?.machine else { return [] }
        let words = query.trimmingCharacters(in: .whitespaces)
        let answer = await server.perhaps(
            "projects/\(projectID)/branches",
            ["hostId": machine, "query": words.isEmpty ? nil : words, "limit": "50"])
        return answer.flatMap {
            try? JSONDecoder().decode(Answer.self, from: Data($0.utf8)).branches
        } ?? []
    }
}
