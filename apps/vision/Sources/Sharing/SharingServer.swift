import Foundation

/// The way to the server for what's passed on. The share sheet has the pairing the app
/// left it, and the app the session of its window.
struct SharingServer: Sendable {
    var get: @Sendable (_ path: String, _ query: [URLQueryItem]) async throws -> Data
    var post: @Sendable (_ path: String, _ json: Data) async throws -> Data
    /// Has it keep a file for a project, and answers what it says of it.
    var upload: @Sendable (_ file: MessageFile, _ project: String) async throws -> Data
}

extension SharingServer {
    init(_ link: ServerLink) {
        self.init(
            get: { try await link.send("GET", $0, query: $1, canRepeat: true) },
            post: { try await link.send("POST", $0, $1, patience: 30) },
            upload: { file, project in
                let boundary = "bb-\(UUID().uuidString)"
                let form = try file.writeForm(boundary)
                defer { try? FileManager.default.removeItem(at: form) }
                return try await link.upload(
                    form, to: "projects/\(project)/attachments",
                    type: "multipart/form-data; boundary=\(boundary)")
            })
    }
}
