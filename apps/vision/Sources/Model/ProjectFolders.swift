import Foundation
import Observation

/// The folders on the server's machines, to make one of them a project.
@MainActor
@Observable
final class ProjectFolders {
    typealias Send = @Sendable (ThreadBoard.Request) async throws -> Data

    struct Machine: Decodable, Identifiable, Equatable, Sendable {
        let id, name: String
        let status: String?
    }

    /// A folder with a repository the agents have worked in.
    struct Repository: Decodable, Identifiable, Equatable, Sendable {
        let path, name: String
        let projectId: String?
        var id: String { path }
    }

    struct Folder: Decodable, Equatable, Sendable {
        struct Entry: Decodable, Identifiable, Equatable, Sendable {
            let kind, name, path: String
            var id: String { path }
        }
        let directory: String
        let entries: [Entry]

        /// A machine with Windows has its own.
        private var separator: Character { directory.contains("\\") ? "\\" : "/" }
        var name: String { Self.name(of: directory) }
        var folders: [Entry] { entries.filter { $0.kind == "directory" } }

        /// The folders around it, the nearest first.
        var parents: [String] {
            var path = directory
            var parents: [String] = []
            while let cut = path.dropLast().lastIndex(of: separator) {
                // What's left of the last one is a root, which ends with it.
                let isRoot = !path[..<cut].contains(separator)
                path = String(isRoot ? path[...cut] : path[..<cut])
                parents.append(path)
            }
            return parents
        }

        func path(to name: String) -> String {
            directory + (directory.hasSuffix(String(separator)) ? "" : String(separator)) + name
        }

        nonisolated static func name(of path: String) -> String {
            path.split { "/\\".contains($0) }.last.map(String.init) ?? path
        }
    }

    /// Those that can be reached.
    private(set) var machines: [Machine] = []
    var machineID: String?
    /// The latest first, without those that are projects; nil until they're read.
    private(set) var repositories: [Repository]?
    private(set) var isAdding = false
    var problem: String?
    @ObservationIgnored private let send: Send

    init(send: @escaping Send) { self.send = send }

    func readMachines() async {
        struct Config: Decodable { let primaryHostId: String? }
        do {
            async let config = try? get(Config.self, "system/config")
            let all = try await get([Machine].self, "hosts")
            machines = all.filter { $0.status ?? "connected" == "connected" }
            let usual = await config?.primaryHostId
            machineID = (machines.first { $0.id == usual } ?? machines.first)?.id
            if machineID == nil { problem = "No machine is connected." }
        } catch {
            problem = error.localizedDescription
        }
    }

    func readRepositories() async {
        struct Answer: Decodable { let repos: [Repository] }
        guard let machineID else { return }
        repositories = nil
        let answer = try? await get(Answer.self, "hosts/\(machineID)/discovered-repos")
        guard machineID == self.machineID, !Task.isCancelled else { return }
        repositories = (answer?.repos ?? []).filter { $0.projectId == nil }
    }

    /// Without a path it's where the person's own files are.
    func folder(at path: String?) async throws -> Folder {
        try await get(
            Folder.self, "hosts/\(machineID ?? "")/directory",
            path.map { [URLQueryItem(name: "path", value: $0)] } ?? [])
    }

    /// Answers where the new one is.
    func makeFolder(named name: String, in folder: Folder) async -> String? {
        struct Input: Encodable { let hostId, path: String }
        let path = folder.path(to: name)
        do {
            _ = try await post("files/mkdir", Input(hostId: machineID ?? "", path: path))
            return path
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }

    /// Answers the project's id.
    func add(_ path: String) async -> String? {
        struct Input: Encodable {
            struct Source: Encodable {
                let hostId: String
                let type = "local_path"
                let path: String
            }
            let name: String
            let source: Source
        }
        struct Added: Decodable { let id: String }
        guard let machineID, !isAdding else { return nil }
        isAdding = true
        defer { isAdding = false }
        do {
            let input = Input(
                name: Folder.name(of: path), source: .init(hostId: machineID, path: path))
            return try JSONDecoder().decode(Added.self, from: await post("projects", input)).id
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }

    private func get<Answer: Decodable>(
        _ type: Answer.Type, _ path: String, _ query: [URLQueryItem] = []
    ) async throws -> Answer {
        try JSONDecoder().decode(
            type, from: await send(.init(method: "GET", path: path, query: query)))
    }

    private func post(_ path: String, _ body: some Encodable) async throws -> Data {
        try await send(.init(method: "POST", path: path, body: try JSONEncoder().encode(body)))
    }
}
