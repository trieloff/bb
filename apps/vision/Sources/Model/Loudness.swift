import Foundation

/// When a thread may notify, as the push notifications plugin keeps it.
enum Loudness: String, CaseIterable, Identifiable, Sendable, Codable {
    case inherit, all, input = "input-only", muted
    var id: Self { self }

    var title: String {
        switch self {
        case .inherit: "As set for all"
        case .all: "Everything"
        case .input: "Needs input only"
        case .muted: "Muted"
        }
    }

    private static let plugin = "plugins/push-notifications/rpc"

    static func reading(_ threadIDs: [String]) -> ThreadBoard.Request {
        .init(
            method: "POST", path: "\(plugin)/threadNotifications.keyed",
            body: try? JSONEncoder().encode(["keys": threadIDs]))
    }

    /// The plugin only names threads that differ from the rest.
    static func levels(_ data: Data) throws -> [String: Loudness] {
        struct Row: Decodable { let own: Loudness }
        return try PluginAnswer.result([String: Row].self, data).mapValues(\.own)
    }

    func setting(_ threadID: String) -> ThreadBoard.Request {
        .init(
            method: "POST", path: "\(Self.plugin)/threadNotifications.set",
            body: try? JSONEncoder().encode(["threadId": threadID, "level": rawValue]))
    }
}
