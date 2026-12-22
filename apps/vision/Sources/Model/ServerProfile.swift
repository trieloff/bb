import Foundation

/// A bb server this app knows how to open.
struct ServerProfile: Codable, Identifiable, Hashable, Sendable {
    enum Mode: String, Codable, Sendable {
        /// An address the person typed: localhost, a LAN or a tailnet server.
        case direct
        /// A server behind bb connect, reached with a paired device credential.
        case connect
    }

    let id: String
    var label: String
    var serverURL: URL
    var mode: Mode
}

/// Names one thread on one server, so a window can find it again after the
/// system restores it.
struct ThreadReference: Codable, Hashable, Sendable {
    let profileID: String
    let threadID: String
    let projectID: String?

    static let personalProjectID = "proj_personal"

    var path: String {
        guard let projectID, projectID != Self.personalProjectID else {
            return "/threads/\(threadID)"
        }
        return "/projects/\(projectID)/threads/\(threadID)"
    }

    /// The thread a page path shows, or nil when it shows something else.
    init?(profileID: String, path: String) {
        let pathname = path.prefix { $0 != "?" && $0 != "#" }
        let parts = pathname.split(separator: "/").map(String.init)
        switch parts.count {
        case 2 where parts[0] == "threads":
            self.init(profileID: profileID, threadID: parts[1], projectID: nil)
        case 4 where parts[0] == "projects" && parts[2] == "threads":
            self.init(profileID: profileID, threadID: parts[3], projectID: parts[1])
        default:
            return nil
        }
    }

    init(profileID: String, threadID: String, projectID: String?) {
        self.profileID = profileID
        self.threadID = threadID
        self.projectID = projectID
    }
}
