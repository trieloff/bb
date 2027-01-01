import Foundation
import Observation

/// Something on its way to a thread, and which one that is to be.
@MainActor
@Observable
final class SharingDesk: Identifiable {
    enum Target: Hashable { case new, thread(String) }

    enum Phase: Equatable {
        case loading, ready
        case failed(String)
    }

    /// The thread that has it now.
    struct Arrival: Equatable { let threadID, projectID: String }

    let matter: SharedMatter
    let files: [SharedFile]
    private(set) var phase = Phase.loading
    private(set) var projects: [ProjectSummary] = []
    private(set) var threads: [ThreadSummary] = []
    /// What each looks like, by its ID; nil until the server has said so.
    private var looks: [String: ThreadLook]?
    /// Pictures of threads that are on the device now.
    private var pictures: Set<String> = []
    /// The project of a new thread.
    private(set) var projectID: String?
    private(set) var target: Target?
    /// The thread found by searching, which would be anywhere in the list.
    private var first: String?
    var note = ""
    var search = ""
    var isSearching = false
    private(set) var isSending = false
    /// Why it wasn't sent.
    var problem: String?

    @ObservationIgnored private let server: SharingServer
    @ObservationIgnored private let settings: UserDefaults
    /// What the server has already, by project and file, for another try.
    @ObservationIgnored private var kept: [String: [UUID: [String: Any]]] = [:]

    init(
        _ matter: SharedMatter, files: [SharedFile] = [], project: String? = nil, server: SharingServer,
        settings: UserDefaults = NewThreadChoices.home()
    ) {
        self.matter = matter
        self.files = files
        self.server = server
        self.settings = settings
        projectID = project
    }

    var canSend: Bool { target != nil && phase == .ready && !isSending }
    var project: ProjectSummary? { projects.first { $0.id == projectID } }

    /// Ends the search, as there's no way to send while it's on.
    func choose(_ target: Target) {
        if case .thread(let id) = target, !search.isEmpty { first = id }
        search = ""
        isSearching = false
        self.target = target
    }

    func choose(project id: String) {
        projectID = id
        target = .new
    }

    // MARK: - Where it can go

    func load() async {
        phase = .loading
        do {
            let answer = try await server.get("sidebar-bootstrap", [])
            let all = try await Task.detached {
                try JSONDecoder().decode(SidebarBootstrap.self, from: answer).summaries(at: .now)
            }.value
            show(all)
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func show(_ all: [ProjectSummary]) {
        threads = all.flatMap(\.threads)
            .filter { $0.id != matter.origin?.threadID && $0.archivedAt == nil }
            .sorted { $0.isPinned != $1.isPinned ? $0.isPinned : $0.updatedAt > $1.updatedAt }
        let own = all.filter { !$0.isPersonal }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        projects = own + all.filter(\.isPersonal)
        let known = Set(projects.map(\.id))
        projectID =
            [projectID, AppGroup.sharingProject, all.recent.first?.id].compactMap(\.self)
            .first(where: known.contains) ?? projects.first?.id
    }

    // MARK: - What they look like

    private struct Wanted: Encodable { let threadIds: [String] }
    private struct Covers: Decodable { let covers: [Cover] }
    /// How many the plugin takes at a time.
    private static let mostAsked = 500

    /// Asks for their colours and pictures. A server without them has none to say, and then a
    /// thread has the colour of its name, as in the app.
    func readLooks() async {
        guard phase == .ready, looks == nil else { return }
        let ids = threads.map(\.id)
        var covers: [Cover] = []
        for start in stride(from: 0, to: ids.count, by: Self.mostAsked) {
            let some = Wanted(threadIds: Array(ids[start..<min(start + Self.mostAsked, ids.count)]))
            let answer = try? await server.post("plugins/decisions/rpc/listCovers", JSONEncoder().encode(some))
            covers += answer.flatMap { try? PluginAnswer.result(Covers.self, $0) }?.covers ?? []
        }
        looks = Dictionary(covers.map { ($0.threadId, $0.look) }) { first, _ in first }
    }

    /// Nil until it's known.
    func look(of thread: ThreadSummary) -> ThreadLook? {
        guard let looks else { return nil }
        if let look = looks[thread.id] { return look }
        let isNamed = thread.projectID != ThreadReference.personalProjectID && !thread.projectName.isEmpty
        return ThreadLook(
            threadID: thread.id, name: isNamed ? thread.projectName : thread.title, isAlone: !isNamed)
    }

    func hasPicture(_ look: ThreadLook) -> Bool { look.picture.map(pictures.contains) ?? false }

    /// Brings a thread's picture, once it's in view.
    func readPicture(of look: ThreadLook?) async {
        guard let hash = look?.picture, !pictures.contains(hash) else { return }
        let get = server.get
        await Thumbnails.bring([hash]) {
            try await get("plugins/decisions/http/cover-picture", [URLQueryItem(name: "hash", value: $0)])
        }
        if Thumbnails.has(hash) { pictures.insert(hash) }
    }

    /// Those with all the words in their title or their project's name, in any order.
    var found: [ThreadSummary] {
        let words = search.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else {
            return threads.filter { $0.id == first } + threads.filter { $0.id != first }
        }
        return threads.filter { thread in
            let name = "\(thread.title) \(thread.projectName)"
            return words.allSatisfy { name.localizedStandardContains($0) }
        }
    }

    // MARK: - Sending

    /// Answers the thread that has it now; nil if it couldn't be sent.
    func send() async -> Arrival? {
        guard canSend, let target else { return nil }
        isSending = true
        defer { isSending = false }
        do {
            switch target {
            case .thread(let id):
                guard let thread = threads.first(where: { $0.id == id }) else { return nil }
                // One at work gets it once it's done.
                let body: [String: Any] = [
                    "input": try await input(in: thread.projectID), "mode": "queue-if-active",
                ]
                _ = try await server.post("threads/\(id)/send", Self.json(body))
                return Arrival(threadID: id, projectID: thread.projectID)
            case .new:
                guard let projectID else { return nil }
                struct Begun: Decodable { let id, projectId: String }
                let input = try await input(in: projectID)
                let terms = await NewThreadChoices(in: settings).terms(in: projectID, ask: server.get)
                let body = Self.opening(input, in: projectID, on: terms)
                let answer = try await server.post("threads", Self.json(body))
                AppGroup.sharingProject = projectID
                let begun = try JSONDecoder().decode(Begun.self, from: answer)
                return Arrival(threadID: begun.id, projectID: begun.projectId)
            }
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }

    /// What begins a thread, with everything the terms don't name as the project usually has it.
    static func opening(
        _ input: [[String: Any]], in project: String, on terms: [String: Any]
    ) -> [String: Any] {
        let usual: [String: Any] = [
            "projectId": project, "origin": "app", "input": input,
            "environment": ["type": "project-default"],
        ]
        return usual.merging(terms) { $1 }
    }

    /// The message as bb takes it.
    private func input(in project: String) async throws -> [[String: Any]] {
        let words = matter.words(under: note)
        var input: [[String: Any]] = words.isEmpty ? [] : [["type": "text", "text": words]]
        for file in files {
            if let part = kept[project]?[file.id] {
                input.append(part)
                continue
            }
            let answer = try await server.upload(try await file.read(), project)
            let part = try Self.part(answer, in: project)
            kept[project, default: [:]][file.id] = part
            input.append(part)
        }
        return input
    }

    /// `answer` is the server's to having got a file.
    private static func part(_ answer: Data, in project: String) throws -> [String: Any] {
        guard let values = try JSONSerialization.jsonObject(with: answer) as? [String: Any],
            let type = values["type"], values["path"] is String
        else { throw URLError(.cannotParseResponse) }
        let names = ["path"] + (type as? String == "localImage" ? [] : ["name", "sizeBytes", "mimeType"])
        var part = values.filter { names.contains($0.key) && !($0.value is NSNull) }
        part["type"] = type
        part["sourceProjectId"] = project
        return part
    }

    private static func json(_ values: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: values, options: [.sortedKeys, .withoutEscapingSlashes])
    }
}
