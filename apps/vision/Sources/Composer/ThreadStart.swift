import Foundation
import Observation

/// What the Decisions plugin has ready for a project's coordinator.
struct CoordinatorSetup: Decodable, Equatable, Sendable {
    let title, brief: String
    /// The threads that look after the project already.
    let coordinators: [String]
}

/// Where a new thread is to run: its project, and the place, machine and branch
/// for that.
@MainActor
@Observable
final class ThreadStart {
    struct Project: Equatable, Identifiable { let id, name: String }

    /// What the person chose for this one alone, as bb's code wants it.
    private struct Chosen: Encodable, Equatable {
        var place, hostId, branch, environmentId: String?
    }

    private(set) var projects: [Project] = []
    /// The same from A to Z, for a menu.
    private(set) var projectsByName: [Project] = []
    private(set) var projectID: String?
    private(set) var places: PromptPlaces?
    /// Whether the server couldn't be asked.
    private(set) var hasFailed = false
    var branch: String? { chosen.branch }
    /// What a coordinator for a project begins with; nil where there can't be one.
    /// It's the last project's until the server has said so for the next.
    private(set) var setup: CoordinatorSetup?
    private var setupProject: String?
    /// Whether the person wants the thread to be one.
    var wantsCoordinator = false {
        didSet {
            guard !wantsCoordinator, coordinatorChoices != nil else { return }
            coordinatorChoices = nil
            change()
        }
    }
    /// What the person made of its brief.
    private var ownBrief: String?
    private var chosen = Chosen()
    /// Whether the agent chooses the place itself.
    @ObservationIgnored private var isWithoutPlace = false
    /// What the person chose while it was to be a coordinator, which is only for that one.
    @ObservationIgnored private var coordinatorChoices: NewThreadChoices?

    /// What else depends on it is to be asked for again.
    @ObservationIgnored var onChange: (() async -> Void)?
    @ObservationIgnored private let server: PromptServer
    @ObservationIgnored private let settings: UserDefaults
    @ObservationIgnored private let home: UserDefaults
    @ObservationIgnored private var bootstrap: String?
    @ObservationIgnored private var reads = 0

    private static let projectKey = "newThreadProject"
    /// Where another thread was, as packages/vision-timeline calls it.
    private static let reuse = "reuse"

    init(server: PromptServer, settings: UserDefaults = .standard) {
        self.server = server
        self.settings = settings
        home = NewThreadChoices.home(of: settings)
    }

    var isReady: Bool { places?.environment != nil }

    /// One is enough for a project.
    var canMakeCoordinator: Bool { setup?.coordinators.isEmpty == true }
    var makesCoordinator: Bool {
        wantsCoordinator && canMakeCoordinator && setupProject == projectID
    }

    /// What a coordinator is told before anything else.
    var brief: String {
        get { ownBrief ?? setup?.brief ?? "" }
        set { ownBrief = newValue == setup?.brief ? nil : newValue }
    }
    var hasOwnBrief: Bool { ownBrief != nil }

    /// What this one begins with, and unless it's a coordinator all others from now on.
    var choices: NewThreadChoices {
        get { coordinatorChoices ?? NewThreadChoices(in: home) }
        set {
            guard newValue != choices else { return }
            if makesCoordinator { coordinatorChoices = newValue } else { newValue.keep(in: home) }
        }
    }

    /// The next one is a thread like any other in a place of its own, unless the person
    /// says so again.
    func forgetWhatWasForOne() {
        wantsCoordinator = false
        ownBrief = nil
        guard chosen.place == Self.reuse else { return }
        chosen = Chosen(hostId: chosen.hostId)
        change()
    }

    /// Begins anew: with that project, or the one used last. The server has to be
    /// asked for one that was just added.
    func open(_ project: String?, isNew: Bool = false) async {
        if let project, project != projectID { chosen = Chosen() }
        await read(project, age: isNew ? .zero : .seconds(10))
    }

    private func read(_ wanted: String?, age: Duration) async {
        guard let bootstrap = await server.perhaps("sidebar-bootstrap", age: age),
            let list = try? JSONDecoder().decode(List.self, from: Data(bootstrap.utf8))
        else {
            hasFailed = projects.isEmpty
            return
        }
        hasFailed = false
        self.bootstrap = bootstrap
        projects = list.projects.map { Project(id: $0.id, name: $0.name) }
        projectsByName = projects.sorted(byName: \.name)
        let known = Set(projects.map(\.id)).union([ThreadReference.personalProjectID])
        let last = settings.string(forKey: Self.projectKey)
        let before = projectID
        projectID =
            [wanted, projectID, last].compactMap(\.self).first(where: known.contains)
            ?? projects.first?.id ?? ThreadReference.personalProjectID
        if projectID != before { forgetWhatWasForOne() }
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
        settings.set(id, forKey: Self.projectKey)
        chosen = Chosen()
        forgetWhatWasForOne()
        change()
    }

    func choose(place id: String) {
        // Another thread's place is only for this one, and what there is without a project
        // says nothing about the others.
        let isForAll = id != Self.reuse && projectID != ThreadReference.personalProjectID
        chosen = Chosen(place: isForAll ? nil : id, hostId: chosen.hostId)
        if isForAll { choices.place = id }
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
        var chosen = chosen
        chosen.place = chosen.place ?? choices.place
        async let config = server.settings()
        async let hosts = server.perhaps("hosts", age: .seconds(10))
        async let providers = server.perhaps(
            "system/environment-providers", ["projectId": projectID], age: .seconds(10))
        async let setup = server.coordinatorSetup(of: projectID)
        let answers = await (config, hosts, Self.list(providers))
        let latest = await setup
        guard read == reads else { return }
        if latest != self.setup { self.setup = latest }
        if setupProject != projectID { setupProject = projectID }
        guard let engine = try? await TimelineEngine.forPrompts() else { return }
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
