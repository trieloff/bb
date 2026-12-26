import Foundation
import Testing

@testable import BBVision

@MainActor
struct ProjectFoldersTests {
    /// Plays the part of the server, and keeps what it was sent.
    private final class Server: @unchecked Sendable {
        let answers: [String: String]
        private(set) var bodies: [String: String] = [:]

        init(_ answers: [String: String]) { self.answers = answers }

        func answer(_ request: ThreadBoard.Request) throws -> Data {
            bodies[request.path] = request.body.map { String(decoding: $0, as: UTF8.self) }
            guard let answer = answers[request.path] else {
                throw ThreadBoard.RequestFailure(status: 404, detail: "Not there")
            }
            return Data(answer.utf8)
        }
    }

    private static let hosts = """
        [{"id":"h1","name":"Old","status":"disconnected"},{"id":"h2","name":"Laptop","status":"connected"},
         {"id":"h3","name":"Studio","status":"connected"}]
        """

    @Test func beginsWhereBBRuns() async {
        let server = Server([
            "hosts": Self.hosts, "system/config": #"{"primaryHostId":"h3"}"#,
            "hosts/h3/discovered-repos": """
            {"repos":[{"path":"/a/new","name":"new","projectId":null},
              {"path":"/a/known","name":"known","projectId":"p"}]}
            """,
        ])
        let folders = ProjectFolders { try server.answer($0) }
        await folders.readMachines()
        #expect(folders.machines.map(\.id) == ["h2", "h3"] && folders.machineID == "h3")
        await folders.readRepositories()
        #expect(folders.repositories?.map(\.path) == ["/a/new"])
    }

    @Test func makesAFolderAProject() async throws {
        let server = Server([
            "hosts": Self.hosts, "projects": #"{"id":"p2","name":"garden"}"#, "files/mkdir": "{}",
        ])
        let folders = ProjectFolders { try server.answer($0) }
        await folders.readMachines()
        let home = ProjectFolders.Folder(directory: "/home/dev", entries: [])
        let path = try #require(await folders.makeFolder(named: "garden", in: home))
        #expect(path == "/home/dev/garden" && server.bodies["files/mkdir"]?.contains("h2") == true)
        #expect(await folders.add(path) == "p2" && folders.problem == nil)
        struct Sent: Decodable {
            struct Source: Decodable { let hostId, type, path: String }
            let name: String
            let source: Source
        }
        let sent = try JSONDecoder().decode(
            Sent.self, from: Data(try #require(server.bodies["projects"]).utf8))
        #expect(sent.name == "garden" && sent.source.path == path)
        #expect(sent.source.type == "local_path" && sent.source.hostId == "h2")
    }

    @Test func saysWhyItCannotBeOne() async {
        let server = Server(["hosts": Self.hosts])
        let folders = ProjectFolders { try server.answer($0) }
        await folders.readMachines()
        #expect(await folders.add("/a") == nil && folders.problem == "Not there")
    }

    @Test func knowsTheFoldersAround() {
        func folder(_ path: String) -> ProjectFolders.Folder { .init(directory: path, entries: []) }
        #expect(folder("/home/dev").parents == ["/home", "/"] && folder("/").parents == [])
        #expect(folder("/").path(to: "a") == "/a" && folder("/").name == "/")
        let windows = folder(#"C:\Users\dev"#)
        #expect(windows.parents == [#"C:\Users"#, #"C:\"#] && windows.name == "dev")
        #expect(windows.path(to: "a") == #"C:\Users\dev\a"#)
    }
}
