import Foundation

/// Links into the app, for what shows its things elsewhere.
enum AppLink {
    /// Only this app has it, so what shows the app's things elsewhere uses this one.
    static let scheme = "bbvision"
    /// Followed by a page's path, as in the web app. The official bb app has it as well, and
    /// where both are installed the system chooses.
    static let bb = "bb"

    static func isOne(_ url: URL) -> Bool { [scheme, bb].contains(url.scheme?.lowercased()) }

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
