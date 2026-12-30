import Foundation

/// What another app asks for with `bb://x-callback-url/…`, and where it wants to hear how
/// that went. See x-callback-url.com.
struct LinkCall: Equatable {
    enum Deed: Equatable {
        case open(AppModel.Link)
        /// The words are put in the box. Only the person sends them.
        case newThread(text: String?, projectID: String?)
        case reply(text: String?, threadID: String)
        /// Is done at once, once the key turns out to be right.
        case act(LinkAct)
    }

    enum Problem: Int, Error {
        case unknownAction = 1
        case incomplete, noServer, busy, noKey, exposedKey, refused

        var message: String {
            switch self {
            case .unknownAction: "DoubbleVision has no such action."
            case .incomplete: "Something the action needs is missing or wrong."
            case .noServer: "DoubbleVision isn’t connected to a bb server."
            case .busy: "DoubbleVision is still sending something else."
            case .noKey: "The key is missing or wrong."
            case .exposedKey: "Use bbvision:// with a key. Another app may get what’s sent to bb://."
            case .refused: "bb didn’t do it."
            }
        }
    }

    static let host = "x-callback-url"

    /// Whether it brings a key. In what an agent wrote that's no link: it may have read the key
    /// in a shortcut.
    static func hasKey(_ url: URL) -> Bool {
        AppLink.isOne(url) && url.host()?.lowercased() == host && Given(url).value("key") != nil
    }

    let deed: Result<Deed, Problem>
    let key: String?
    private let success, failure, cancel: URL?

    /// Reads the part after the host, such as `/reply?thread=…`.
    @MainActor
    init(_ url: URL, on profileID: String?) {
        let given = Given(url)
        success = given.answer("x-success")
        failure = given.answer("x-error")
        cancel = given.answer("x-cancel")
        key = given.value("key")
        let action = url.path().split(separator: "/").joined(separator: "/")
        let deed = Self.deed(action, given, on: profileID, hasKey: key != nil)
        self.deed =
            if key != nil, url.scheme?.lowercased() != AppLink.scheme {
                .failure(.exposedKey)
            } else if case .success(.act(let act)) = deed, act.tellsWords,
                success.map(Self.isWebsite) ?? true
            {
                // There'd be nobody to tell, or somebody who mustn't know.
                .failure(.incomplete)
            } else {
                deed
            }
    }

    @MainActor
    private static func deed(
        _ action: String, _ given: Given, on profileID: String?, hasKey: Bool
    ) -> Result<Deed, Problem> {
        let (text, thread, project) = (given.value("text"), given.id("thread"), given.id("project"))
        func act(_ act: LinkAct?) -> Result<Deed, Problem> {
            hasKey ? act.map { .success(.act($0)) } ?? .failure(.incomplete) : .failure(.noKey)
        }
        // One that's there but wrong mustn't be taken for none.
        if given.value("thread") != nil && thread == nil || given.value("project") != nil && project == nil {
            return .failure(.incomplete)
        }
        switch action {
        case "open":
            let link: AppModel.Link? =
                if let thread {
                    .page(path: "/threads/\(thread)", message: given.value("message").flatMap { Int($0) })
                } else {
                    given.value("path").flatMap { Self.link($0, on: profileID) }
                }
            return link.map { .success(.open($0)) } ?? .failure(.incomplete)
        case "new-thread" where hasKey:
            return act(text.map { .begin($0, projectID: project ?? ThreadReference.personalProjectID) })
        case "new-thread":
            return .success(.newThread(text: text, projectID: project))
        case "reply":
            guard let thread else { return .failure(.incomplete) }
            return hasKey ? act(text.map { .send($0, threadID: thread) }) : .success(.reply(text: text, threadID: thread))
        case "settle":
            return act(thread.map { .settle(threadID: $0) })
        case "snooze":
            guard let thread, let until = given.time else { return act(nil) }
            return act(.snooze(threadID: thread, until: until))
        case "answer":
            let reply = LinkAct.Reply(
                entryID: given.value("entry"), threadID: thread, choices: given.values("choice"), text: text)
            let isWhole = (reply.entryID ?? reply.threadID) != nil && (!reply.choices.isEmpty || text != nil)
            return act(isWhole ? .answer(reply) : nil)
        case "read":
            return act(thread.map { .read(threadID: $0) })
        case "waiting":
            return act(.waiting)
        default:
            return .failure(.unknownAction)
        }
    }

    /// The parameters.
    private struct Given {
        private let items: [URLQueryItem]

        init(_ url: URL) {
            items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        }

        func values(_ name: String) -> [String] {
            items.filter { $0.name == name }.compactMap(\.value).filter { !$0.isEmpty }
        }

        func value(_ name: String) -> String? { values(name).first }

        func id(_ name: String) -> String? {
            value(name).flatMap { $0.wholeMatch(of: /[A-Za-z0-9_\-]+/) == nil ? nil : $0 }
        }

        func answer(_ name: String) -> URL? {
            value(name).flatMap { BridgeMessage.applicationURL($0) ?? BridgeMessage.webURL($0) }
        }

        /// From now on in minutes, or a time as ISO 8601 has it. Nil for one that's past.
        var time: Date? {
            if let minutes = value("minutes") {
                return Double(minutes).flatMap { (1...525_600).contains($0) ? .now + $0 * 60 : nil }
            }
            guard let until = value("until") else { return nil }
            let fine = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
            let date = (try? Date(until, strategy: .iso8601)) ?? (try? Date(until, strategy: fine))
            return date.flatMap { $0 > .now ? $0 : nil }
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
        succeeded(with: threadID.map { [.init(name: "thread", value: $0)] } ?? [])
    }

    func succeeded(with found: [URLQueryItem]) -> URL? { success?.telling(found) }

    /// - Parameter reason: what the server said of it. It may name what's in a thread, which is
    ///   no website's business.
    func failed(_ problem: Problem, because reason: String? = nil) -> URL? {
        guard let failure else { return nil }
        let words = Self.isWebsite(failure) ? nil : reason
        return failure.telling([
            .init(name: "errorCode", value: String(problem.rawValue)),
            .init(name: "errorMessage", value: words ?? problem.message),
        ])
    }

    var cancelled: URL? { cancel }

    private static func isWebsite(_ url: URL) -> Bool { BridgeMessage.webURL(url.absoluteString) != nil }

    /// Whether to ask before going there. Any website can have written the address, and unlike
    /// iOS a Mac opens other apps without a question.
    /// - Parameter hasActed: whether the person has just sent or closed what the link was for,
    ///   or the link had the key.
    static func asks(
        before url: URL, hasActed: Bool, onMac: Bool = ProcessInfo.processInfo.isMacCatalystApp
    ) -> Bool {
        onMac && !hasActed && !isWebsite(url)
    }
}

extension String {
    /// Whether these are lines of it already, from beginning to end.
    func hasLines(_ lines: String) -> Bool { "\n\(self)\n".contains("\n\(lines)\n") }
}

extension URL {
    private static let plain = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// With these after what it asks already. Some apps read a plus as a space, so nothing is
    /// left as it is that could mean something.
    fileprivate func telling(_ items: [URLQueryItem]) -> URL? {
        guard !items.isEmpty, var parts = URLComponents(url: self, resolvingAgainstBaseURL: false) else { return self }
        let own = parts.percentEncodedQuery.flatMap { $0.isEmpty ? nil : [$0] } ?? []
        let new = items.map { "\($0.name)=\(($0.value ?? "").addingPercentEncoding(withAllowedCharacters: Self.plain) ?? "")" }
        parts.percentEncodedQuery = (own + new).joined(separator: "&")
        return parts.url
    }
}
