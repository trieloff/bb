import Foundation
import Observation
import UIKit

/// What bb's Unfurl plugin knows of the links in messages, for as long as the app
/// has the server. Without the plugin there's nothing, and links are only links.
@MainActor
@Observable
final class LinkPreviews {
    /// As the person set the plugin up.
    struct Limits: Decodable, Equatable, Sendable {
        let standalone, touchCards, prActions: Bool
        let maxStandalone, maxCompact: Int

        /// Those of a message that get a card: the ones on lines of their own, then
        /// the others, in the message's order.
        func chosen(from links: [MessageText.Link]) -> [URL] {
            let own = standalone ? links.filter(\.isAlone).prefix(maxStandalone).map(\.url) : []
            let others = touchCards
                ? links.map(\.url).filter { !own.contains($0) }.prefix(maxCompact) : []
            let chosen = Set(own + others)
            return links.map(\.url).filter(chosen.contains)
        }
    }

    struct Preview: Decodable, Equatable, Sendable {
        struct Image: Decodable, Equatable, Sendable {
            let src: String
            let alt: String?
        }
        let domain, title: String
        let description, siteName, detail: String?
        let image: Image?
        let largeImage: Bool
        let favicon: String?
    }

    enum Answer: Equatable, Sendable {
        case preview(Preview)
        /// The plugin has no card for it.
        case none
    }

    private(set) var limits: Limits?
    private(set) var answers: [URL: Answer] = [:]
    private(set) var states: [URL: PullRequest.State] = [:]
    @ObservationIgnored private var askedLimits: Date?
    @ObservationIgnored private var going: [URL: Task<Void, Never>] = [:]
    @ObservationIgnored private var askedState: [URL: Date] = [:]
    @ObservationIgnored private let images = NSCache<NSString, UIImage>()

    /// Learns whether there is such a plugin, before the first message shows.
    func prepare(_ session: ServerSession) async {
        let isFirst = askedLimits == nil
        if let askedLimits, askedLimits.timeIntervalSinceNow > -300 { return }
        askedLimits = .now
        let asking = Task {
            do {
                let new = try await Self.call("config", Nothing(), Limits.self, session)
                if new != limits { limits = new }
            } catch let failure as ThreadBoard.RequestFailure where failure.isMissing {
                limits = nil
            } catch {
                // It may answer another time.
                askedLimits = nil
            }
        }
        if isFirst { await asking.value }
    }

    /// Those a message has cards for.
    func cards(for text: MessageText, on server: URL) -> [URL] {
        guard let limits, !PullRequestLink.isRequest(text.source) else { return [] }
        return limits.chosen(
            from: text.links.filter { Self.isPublic($0.url) && $0.url.host() != server.host() })
    }

    func load(_ url: URL, _ session: ServerSession) async {
        guard answers[url] == nil else { return }
        let task = going[url] ?? Task {
            struct Input: Encodable { let url: String }
            struct Result: Decodable {
                let ok: Bool
                let preview: Preview?
            }
            let input = Input(url: url.absoluteString)
            // One that can't be reached is asked for again another time.
            if let result = try? await Self.call("unfurl", input, Result.self, session) {
                answers[url] = result.preview.map(Answer.preview) ?? Answer.none
            }
            going[url] = nil
        }
        going[url] = task
        await task.value
    }

    /// Asks again for one that may have changed since.
    func loadState(of pull: PullRequestLink, _ session: ServerSession) async {
        let isOver = states[pull.url] == .merged || states[pull.url] == .closed
        if let asked = askedState[pull.url], isOver || asked.timeIntervalSinceNow > -60 { return }
        askedState[pull.url] = .now
        struct Input: Encodable { let url: String }
        struct Result: Decodable { let state: PullRequest.State? }
        let input = Input(url: pull.url.absoluteString)
        guard let result = try? await Self.call("prState", input, Result.self, session) else { return }
        states[pull.url] = result.state
    }

    /// Has the thread's agent do it. Answers whether it has to finish something first.
    func ask(
        _ action: PullRequestLink.Action, _ pull: PullRequestLink, in threadID: String, _ session: ServerSession
    ) async throws -> Bool {
        struct Input: Encodable { let threadId, url, action: String }
        struct Result: Decodable { let delivery: String }
        let input = Input(threadId: threadID, url: pull.url.absoluteString, action: action.rawValue)
        let result = try await Self.call("prAction", input, Result.self, session)
        askedState[pull.url] = nil
        return result.delivery == "queued"
    }

    /// The plugin hands them on, so that no one else learns who looks.
    func image(_ source: String, fitting side: Double, _ session: ServerSession) async -> UIImage? {
        if let image = images.object(forKey: source as NSString) { return image }
        guard let parts = URLComponents(string: source), parts.path.hasPrefix("/api/v1/"),
            let data = try? await ThreadBoard.send(
                .init(
                    method: "GET", path: String(parts.path.dropFirst("/api/v1/".count)),
                    query: parts.queryItems ?? []), session),
            let image = await PictureReader.image(in: data, fitting: side)
        else { return nil }
        images.setObject(image, forKey: source as NSString)
        return image
    }

    private struct Nothing: Encodable {
        func encode(to encoder: any Encoder) throws {
            var value = encoder.singleValueContainer()
            try value.encodeNil()
        }
    }

    private static func call<Result: Decodable>(
        _ method: String, _ input: some Encodable, _ type: Result.Type, _ session: ServerSession
    ) async throws -> Result {
        let data = try await ThreadBoard.send(
            .init(method: "POST", path: "plugins/unfurl/rpc/\(method)", body: try JSONEncoder().encode(input)),
            session)
        return try PluginAnswer.result(type, data)
    }

    /// The plugin refuses the others, but has to be asked first.
    nonisolated static func isPublic(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased(), host.contains("."), url.user() == nil,
            !host.hasSuffix(".local"), !host.hasSuffix(".localhost"), !host.hasSuffix(".getbb.app")
        else { return false }
        return host.contains { !$0.isNumber && $0 != "." }
    }
}

/// A pull request on GitHub, by the address of any of its pages.
struct PullRequestLink: Equatable, Hashable, Sendable {
    enum Action: String, CaseIterable, Identifiable, Sendable {
        case merge, close
        var id: Self { self }
        var title: String { self == .merge ? "Merge" : "Close" }
    }

    let name: String
    let url: URL

    init?(_ url: URL) {
        guard ["github.com", "www.github.com"].contains(url.host()?.lowercased()) else { return nil }
        let parts = url.pathComponents.dropFirst()
        guard parts.count >= 4, parts[parts.startIndex + 2] == "pull",
            let number = Int(parts[parts.startIndex + 3]), number > 0
        else { return nil }
        let (owner, project) = (parts[parts.startIndex], parts[parts.startIndex + 1])
        guard let url = URL(string: "https://github.com/\(owner)/\(project)/pull/\(number)") else { return nil }
        name = "\(project)#\(number)"
        self.url = url
    }

    /// Whether a message is what the plugin wrote for one of its buttons. The person
    /// just saw that card.
    static func isRequest(_ text: String) -> Bool {
        text.contains("button on this pull request's link preview.")
    }
}

extension MessageText {
    struct Link: Equatable, Sendable {
        let url: URL
        /// Whether it has a line to itself.
        let isAlone: Bool
    }

    /// The pages it leads to, each once.
    static func links(in blocks: [Block]) -> [Link] {
        var links: [Link] = []
        func add(_ text: AttributedString, inParagraph: Bool = false) {
            for run in text.runs {
                guard let link = run.link, ["http", "https"].contains(link.scheme?.lowercased()),
                    let url = withoutFragment(link)
                else { continue }
                let isAlone = inParagraph && isAlone(run.range, in: text)
                if let known = links.firstIndex(where: { $0.url == url }) {
                    if isAlone { links[known] = Link(url: url, isAlone: true) }
                } else {
                    links.append(Link(url: url, isAlone: isAlone))
                }
            }
        }
        func walk(_ blocks: [Block], isInside: Bool) {
            for block in blocks {
                switch block {
                case .paragraph(let text): add(text, inParagraph: !isInside)
                case .heading(_, let text): add(text)
                case .quote(let blocks): walk(blocks, isInside: isInside)
                case .list(let items): items.forEach { walk($0.blocks, isInside: true) }
                case .table(let table): table.rows.joined().forEach { add($0) }
                case .code, .pictures, .page, .unfinishedPage, .rule: break
                }
            }
        }
        walk(blocks, isInside: false)
        return links
    }

    private static func withoutFragment(_ url: URL) -> URL? {
        guard url.fragment() != nil, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return url }
        parts.fragment = nil
        return parts.url
    }

    private static func isAlone(_ range: Range<AttributedString.Index>, in text: AttributedString) -> Bool {
        let isBeside = { (character: Character) in !character.isWhitespace && !character.isPunctuation }
        let before = text.characters[..<range.lowerBound].reversed().prefix { !$0.isNewline }
        let after = text.characters[range.upperBound...].prefix { !$0.isNewline }
        return !before.contains(where: isBeside) && !after.contains(where: isBeside)
    }
}
