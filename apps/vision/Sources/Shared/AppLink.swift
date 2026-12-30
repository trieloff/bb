import Foundation

/// Links into the app, for what shows its things elsewhere.
enum AppLink {
    static let scheme = "bbvision"

    static let inbox = URL(string: "\(scheme)://inbox")!
    static let work = URL(string: "\(scheme)://work")!
    static let projects = URL(string: "\(scheme)://projects")!

    /// The Inbox with this in front.
    static func inbox(_ entry: Attention.Entry) -> URL {
        inbox.appending(queryItems: [
            .init(name: "thread", value: entry.threadID),
            .init(name: "project", value: entry.projectID),
            .init(name: "entry", value: entry.id),
        ])
    }

    static func thread(_ id: String) -> URL {
        URL(string: "\(scheme)://threads")!.appending(path: id)
    }
}
