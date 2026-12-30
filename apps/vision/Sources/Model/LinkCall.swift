import Foundation

/// What another app asks for with `bb://x-callback-url/…`, and where it wants to hear how
/// that went. See x-callback-url.com.
struct LinkCall: Equatable {
    enum Deed: Equatable {
        case open(AppModel.Link)
        /// The words are put in the box. Only the person sends them.
        case newThread(text: String?, projectID: String?)
        case reply(text: String?, threadID: String)
    }

    enum Problem: Int, Error {
        case unknownAction = 1
        case incomplete, noServer, busy

        var message: String {
            switch self {
            case .unknownAction: "DoubbleVision has no such action."
            case .incomplete: "Something the action needs is missing or wrong."
            case .noServer: "DoubbleVision isn’t connected to a bb server."
            case .busy: "DoubbleVision is still sending something else."
            }
        }
    }

    static let host = "x-callback-url"

    let deed: Result<Deed, Problem>
    private let success, failure, cancel: URL?

    /// Reads the part after the host, such as `/reply?thread=…`.
    @MainActor
    init(_ url: URL, on profileID: String?) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        func id(_ name: String) -> String? {
            value(name).flatMap { $0.wholeMatch(of: /[A-Za-z0-9_\-]+/) == nil ? nil : $0 }
        }
        func answer(_ name: String) -> URL? {
            value(name).flatMap { BridgeMessage.applicationURL($0) ?? BridgeMessage.webURL($0) }
        }
        success = answer("x-success")
        failure = answer("x-error")
        cancel = answer("x-cancel")

        switch url.path().split(separator: "/").joined(separator: "/") {
        case "open":
            let link: AppModel.Link? =
                if let thread = id("thread") {
                    .page(path: "/threads/\(thread)", message: value("message").flatMap { Int($0) })
                } else {
                    value("path").flatMap { Self.link($0, on: profileID) }
                }
            deed = link.map { .success(.open($0)) } ?? .failure(.incomplete)
        case "new-thread":
            let isWrong = value("project") != nil && id("project") == nil
            deed =
                isWrong
                ? .failure(.incomplete)
                : .success(.newThread(text: value("text"), projectID: id("project")))
        case "reply":
            deed =
                id("thread").map { .success(.reply(text: value("text"), threadID: $0)) }
                ?? .failure(.incomplete)
        default:
            deed = .failure(.unknownAction)
        }
    }

    /// A place in the app, as what follows `bb://`. No other call, and no pairing.
    @MainActor
    private static func link(_ path: String, on profileID: String?) -> AppModel.Link? {
        let place = path.drop { $0 == "/" }
        guard !place.lowercased().hasPrefix(host),
            let url = URL(string: "\(AppLink.bb)://\(place)"),
            let link = AppModel.link(url, on: profileID)
        else { return nil }
        switch link {
        case .page, .visit: return link
        case .pair, .thread, .call: return nil
        }
    }

    // MARK: - Where to go afterwards

    /// - Parameter threadID: the thread it was about, or that came of it.
    func succeeded(with threadID: String?) -> URL? {
        guard let threadID else { return success }
        return success?.appending(queryItems: [.init(name: "thread", value: threadID)])
    }

    func failed(_ problem: Problem) -> URL? {
        failure?.appending(queryItems: [
            .init(name: "errorCode", value: String(problem.rawValue)),
            .init(name: "errorMessage", value: problem.message),
        ])
    }

    var cancelled: URL? { cancel }

    /// Whether to ask before going there. Any website can have written the address, and unlike
    /// iOS a Mac opens other apps without a question.
    /// - Parameter hasActed: whether the person has just sent or closed what the link was for.
    static func asks(
        before url: URL, hasActed: Bool, onMac: Bool = ProcessInfo.processInfo.isMacCatalystApp
    ) -> Bool {
        onMac && !hasActed && BridgeMessage.webURL(url.absoluteString) == nil
    }
}
