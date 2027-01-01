import Foundation
import Observation
import UIKit

/// Who takes the pictures, for tests to stand in.
@MainActor
protocol TakesPagePictures {
    func shoot(_ url: URL, width: Double) async -> PageCamera.Outcome<PageCamera.Shot>
    func shootPost(_ url: URL) async -> PageCamera.Outcome<PageCamera.PostShot>
    func comesIntoView() async
}

extension PageCamera: TakesPagePictures {}

/// What bb's Unfurl plugin knows of the links in messages, for as long as the app
/// has the server. Without the plugin there's nothing, and links are only links.
@MainActor
@Observable
final class LinkPreviews {
    /// As the person set the plugin up. How many cards they allow a message is about
    /// the web app, which has them one below the other.
    struct Wishes: Decodable, Equatable, Sendable {
        let standalone, touchCards, prActions: Bool
        let maxStandalone, maxCompact: Int

        /// Those of a message that get a card.
        func chosen(from links: [MessageText.Link]) -> [URL] {
            links.filter { $0.isAlone && standalone && maxStandalone > 0 || touchCards && maxCompact > 0 }
                .map(\.url)
        }
    }

    struct Preview: Decodable, Equatable, Sendable {
        struct Image: Decodable, Equatable, Sendable {
            let src: String
            let alt: String?
        }
        let domain, title: String
        private(set) var description, siteName, detail, author: String?
        private(set) var image: Image?
        private(set) var favicon: String?
        let kind: String?
        /// What only newer plugins tell.
        private(set) var avatar: String?
        private(set) var published: Date?
        private(set) var github: GitHub?
        private(set) var post: Post?
        private(set) var code: Code?
        /// After how many seconds it may have changed.
        private(set) var refreshAfter: Double?

        init(domain: String, title: String, kind: String?) {
            (self.domain, self.title, self.kind) = (domain, title, kind)
        }

        private enum CodingKeys: CodingKey {
            case domain, title, description, siteName, detail, author, image, favicon, kind
            case avatar, publishedAt, github, post, code, refreshAfter
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            func optional<Value: Decodable>(_ type: Value.Type, _ key: CodingKeys) -> Value? {
                (try? values.decodeIfPresent(type, forKey: key)) ?? nil
            }
            domain = try values.decode(String.self, forKey: .domain)
            title = try values.decode(String.self, forKey: .title)
            (description, siteName) = (optional(String.self, .description), optional(String.self, .siteName))
            (detail, author) = (optional(String.self, .detail), optional(String.self, .author))
            (image, favicon) = (optional(Image.self, .image), optional(String.self, .favicon))
            (kind, avatar) = (optional(String.self, .kind), optional(String.self, .avatar))
            published = optional(String.self, .publishedAt).flatMap(Self.date)
            (github, post) = (optional(GitHub.self, .github), optional(Post.self, .post))
            (code, refreshAfter) = (optional(Code.self, .code), optional(Double.self, .refreshAfter))
        }

        static func date(_ text: String) -> Date? {
            (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
                ?? (try? Date(text, strategy: .iso8601))
        }

        /// What there is to see of one without a picture is the page itself.
        var isPage: Bool { image == nil && ["page", "article", "post", "video"].contains(kind) }
    }

    enum Answer: Equatable, Sendable {
        case preview(Preview)
        /// The plugin has no card for it.
        case none
    }

    private(set) var wishes: Wishes?
    private(set) var answers: [URL: Answer] = [:]
    private(set) var states: [URL: PullState] = [:]
    /// Pages there's no picture of.
    private(set) var blanks: Set<URL> = []
    /// When those of them were tried that say nothing for good.
    @ObservationIgnored private var missed: [URL: Date] = [:]
    @ObservationIgnored private var askedWishes: Date?
    @ObservationIgnored private var asked: [URL: Date] = [:]
    @ObservationIgnored private var videos: Set<URL> = []
    @ObservationIgnored private var going: [URL: Task<Bool, Never>] = [:]
    @ObservationIgnored private var askedState: [URL: Date] = [:]
    @ObservationIgnored private var titles: [URL: String] = [:]
    @ObservationIgnored private var signs: [URL: Task<UIImage?, Never>] = [:]
    @ObservationIgnored private let images = NSCache<NSString, UIImage>()
    @ObservationIgnored private let camera: any TakesPagePictures
    /// Tests set it.
    @ObservationIgnored var now: () -> Date = { .now }

    /// How long a page that couldn't be seen is left alone.
    private static let patience = 300.0

    init(camera: any TakesPagePictures = PageCamera()) { self.camera = camera }

    /// Learns whether there is such a plugin, before the first message shows.
    func prepare(_ session: ServerSession) async {
        forgetMissed()
        let isFirst = askedWishes == nil
        if let askedWishes, askedWishes.timeIntervalSinceNow > -300 { return }
        askedWishes = .now
        let asking = Task {
            do {
                let new = try await Self.call("config", Nothing(), Wishes.self, session)
                if new != wishes { wishes = new }
            } catch let failure as ThreadBoard.RequestFailure where failure.isMissing {
                wishes = nil
            } catch {
                // It may answer another time.
                askedWishes = nil
            }
        }
        if isFirst { await asking.value }
    }

    /// A page that only couldn't be seen gets another try in the next thread that opens, and not
    /// where its card would come into view.
    private func forgetMissed() {
        for (url, date) in missed where answers[url] == Answer.none {
            if now().timeIntervalSince(date) > Self.patience { answers[url] = nil }
        }
    }

    /// Those a message has cards for.
    func cards(for text: MessageText, on server: URL) -> [URL] {
        guard let wishes, !PullRequestLink.isRequest(text.source) else { return [] }
        return wishes.chosen(
            from: text.links.filter { Self.isPublic($0.url) && $0.url.host() != server.host() })
    }

    /// Whether its card says what a pull request is called, as far as that's known yet. Of one
    /// that isn't public it may only have the number.
    func tellsTitle(_ url: URL) -> Bool {
        switch answers[url] {
        case .some(.preview(let preview)): preview.title != PullRequestLink(url)?.name
        case .some(.none): false
        case nil: true
        }
    }

    /// Whether what's known of it may no longer be so.
    private func isOld(_ url: URL) -> Bool {
        guard case .preview(let preview) = answers[url], let after = preview.refreshAfter, let asked = asked[url]
        else { return false }
        return asked.timeIntervalSinceNow < -after
    }

    /// With the app out of view it goes on once that's back, if the card still shows.
    func load(_ url: URL, _ session: ServerSession) async {
        while answers[url] == nil || isOld(url) {
            let task = going[url] ?? Task {
                let isHidden = await ask(about: url, session)
                going[url] = nil
                return isHidden
            }
            going[url] = task
            guard await task.value else { return }
            await camera.comesIntoView()
            if Task.isCancelled { return }
        }
    }

    /// Answers whether the app was out of view for it.
    private func ask(about url: URL, _ session: ServerSession) async -> Bool {
        struct Input: Encodable { let url: String }
        struct Result: Decodable {
            let preview: Preview?
            let reason: String?
        }
        let input = Input(url: url.absoluteString)
        // One that can't be reached is asked for again another time.
        guard let result = try? await Self.call("unfurl", input, Result.self, session) else { return false }
        var preview = result.preview
        if answers[url] == nil, let reason = result.reason, Self.isWorthATry(reason) {
            switch await shot(ofPage: url) {
            case .shot(let shot):
                let host = url.host()?.replacing(/^www\./, with: "") ?? ""
                preview = Preview(domain: host, title: shot.title ?? host, kind: "page")
            // A card that only has its address would say less than the link.
            case .nothing, .missed: break
            case .hidden: return true
            }
        }
        if preview == nil, let pull = PullRequestLink(url) { preview = await known(pull, session) }
        asked[url] = .now
        // One that showed doesn't go again.
        if let preview, answers[url] != .preview(preview) {
            answers[url] = .preview(preview)
        } else if answers[url] == nil {
            answers[url] = Answer.none
        }
        return false
    }

    /// Whether a page may show to a browser what it doesn't tell the plugin.
    nonisolated static func isWorthATry(_ reason: String) -> Bool {
        ["no-metadata", "timeout", "http-403", "http-429"].contains(reason)
    }

    /// Whether the plugin knows such pages by other means, or they show nothing to one
    /// without an account. A picture of those tells less than their address.
    nonisolated static func isBetterRead(_ url: URL) -> Bool {
        let host = url.host()?.lowercased().replacing(/^(?:www|mobile|m)\./, with: "") ?? ""
        return ["github.com", "gist.github.com", "x.com", "twitter.com", "npmjs.com"].contains(host)
            || host == "developer.apple.com" && url.path().hasPrefix("/documentation")
    }

    /// Whether its picture is one of the page itself, taken here.
    func isPictured(_ preview: Preview, _ url: URL) -> Bool {
        preview.isPage && !isBlank(url) && !Self.isBetterRead(url) && PageCamera.mayOpen(url)
    }

    /// Whether it's a post whose photo the plugin only knows of. X shows it to this device.
    func hasPhoto(_ preview: Preview, _ url: URL) -> Bool {
        preview.post?.media != nil && preview.image == nil && !isBlank(url) && PageCamera.embed(of: url) != nil
    }

    /// Of one that isn't public, bb itself may still know how it stands.
    private func known(_ pull: PullRequestLink, _ session: ServerSession) async -> Preview? {
        await loadState(of: pull, session)
        return states[pull.url] == nil ? nil : Preview(domain: "github.com", title: pull.name, kind: nil)
    }

    /// Whether there's none of it, and it's too early to try again.
    private func isBlank(_ url: URL) -> Bool {
        blanks.contains(url) && missed[url].map { now().timeIntervalSince($0) > Self.patience } != true
    }

    /// Takes one unless it's known that there's none, and notes what the page said.
    private func take<Shot>(
        _ url: URL, _ shoot: () async -> PageCamera.Outcome<Shot>
    ) async -> PageCamera.Outcome<Shot> {
        if isBlank(url) { return missed[url] == nil ? .nothing : .missed }
        let outcome = await shoot()
        switch outcome {
        case .shot:
            missed[url] = nil
            if blanks.contains(url) { blanks.remove(url) }
        case .nothing where !Task.isCancelled:
            missed[url] = nil
            blanks.insert(url)
        case .missed where !Task.isCancelled:
            missed[url] = now()
            blanks.insert(url)
        case .nothing, .missed, .hidden: break
        }
        return outcome
    }

    /// Tries again once the app is back in view, for as long as somebody waits for it.
    private func shown<Shot>(_ take: () async -> PageCamera.Outcome<Shot>) async -> Shot? {
        while !Task.isCancelled {
            switch await take() {
            case .shot(let shot): return shot
            case .nothing, .missed: return nil
            case .hidden: await camera.comesIntoView()
            }
        }
        return nil
    }

    /// Of the page itself, as this device sees it.
    func picture(ofPage url: URL) async -> UIImage? { await shown { await shot(ofPage: url) }?.image }

    private func shot(ofPage url: URL) async -> PageCamera.Outcome<PageCamera.Shot> {
        let key = "page \(url.absoluteString)" as NSString
        if let image = images.object(forKey: key) { return .shot(.init(image: image, title: titles[url])) }
        return await take(url) {
            guard PageCamera.mayOpen(url), !Self.isBetterRead(url) else { return .nothing }
            let outcome = await camera.shoot(url, width: LinkCard.widest)
            if case .shot(let shot) = outcome {
                titles[url] = shot.title
                images.setObject(shot.image, forKey: key)
            }
            return outcome
        }
    }

    func pictures(ofPost url: URL) async -> PageCamera.PostShot? {
        let (photo, face) = ("photo \(url.absoluteString)" as NSString, "face \(url.absoluteString)" as NSString)
        if let image = images.object(forKey: photo) {
            return .init(photo: image, face: images.object(forKey: face), isVideo: videos.contains(url))
        }
        guard let shot = await shown({ await take(url) { await camera.shootPost(url) } }) else { return nil }
        images.setObject(shot.photo, forKey: photo)
        if shot.isVideo { videos.insert(url) }
        if let image = shot.face { images.setObject(image, forKey: face) }
        return shot
    }

    /// Whether it's a pull request that one can still close or merge, as far as that's known.
    func isOpen(_ url: URL) -> Bool {
        guard let pull = PullRequestLink(url), !pull.isOnlyPart else { return false }
        let known = preview(of: url)?.github?.sign
        return (states[pull.url]?.sign(knowing: known) ?? known)?.isDone != true
    }

    /// Asks again for one that may have changed since.
    func loadState(of pull: PullRequestLink, _ session: ServerSession) async {
        let isOver = states[pull.url]?.sign(knowing: nil).isDone == true
        if let asked = askedState[pull.url], isOver || asked.timeIntervalSinceNow > -60 { return }
        askedState[pull.url] = .now
        struct Input: Encodable { let url: String }
        struct Result: Decodable {
            let state: PullRequest.State?
            let inMergeQueue: Bool?
        }
        let input = Input(url: pull.url.absoluteString)
        guard let result = try? await Self.call("prState", input, Result.self, session) else { return }
        states[pull.url] = result.state.map { PullState(state: $0, inMergeQueue: result.inMergeQueue) }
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
            // Many a site's icon is an SVG.
            let (picture, _) = await ThreadBoard.readable(data),
            let image = await PictureReader.image(in: picture, fitting: side)
        else { return nil }
        images.setObject(image, forKey: source as NSString)
        return image
    }

    /// The icon of the site a page is on, asked for once for all of its pages.
    func icon(of url: URL, fitting side: Double, _ session: ServerSession) async -> UIImage? {
        guard let site = Self.site(of: url), site.host() != session.profile.serverURL.host() else { return nil }
        let task = signs[site] ?? Task {
            struct Input: Encodable { let url: String }
            struct Result: Decodable { let preview: Preview? }
            let input = Input(url: site.absoluteString)
            guard let result = try? await Self.call("unfurl", input, Result.self, session) else {
                // It may answer another time.
                signs[site] = nil
                return nil
            }
            guard let source = result.preview?.favicon else { return nil }
            let icon = await image(source, fitting: side, session)
            if icon == nil { signs[site] = nil }
            return icon
        }
        signs[site] = task
        return await task.value
    }

    /// Where a site begins. The address of a page someone has open may be good only once, or
    /// tell a secret, so nobody else is to open that.
    nonisolated static func site(of url: URL) -> URL? {
        guard ["http", "https"].contains(url.scheme?.lowercased()), isPublic(url),
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: true)
        else { return nil }
        (parts.path, parts.query, parts.fragment) = ("/", nil, nil)
        return parts.url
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

        /// One in the queue is as good as merged, and one that's done stays as it is.
        static func offered(for sign: GitHubSign?) -> [Self] {
            if sign?.isDone == true { return [] }
            return sign == .pullQueued ? [.close] : [.close, .merge]
        }
    }

    let name: String
    let url: URL
    /// Whether the address is that of a comment or a commit in it.
    let isOnlyPart: Bool

    init?(_ url: URL) {
        guard ["github.com", "www.github.com"].contains(url.host()?.lowercased()) else { return nil }
        let parts = url.pathComponents.dropFirst()
        guard parts.count >= 4, parts[parts.startIndex + 2] == "pull",
            let number = Int(parts[parts.startIndex + 3]), number > 0
        else { return nil }
        let (owner, project) = (parts[parts.startIndex], parts[parts.startIndex + 1])
        guard let whole = URL(string: "https://github.com/\(owner)/\(project)/pull/\(number)") else { return nil }
        name = "\(project)#\(number)"
        isOnlyPart = url.fragment()?.contains(/^(?:issuecomment|discussion_r|r\d|pullrequestreview)/) == true
            || parts.count >= 6 && parts[parts.startIndex + 4] == "commits"
        self.url = whole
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
                    let url = withoutFragment(link), !Recording.isOne(url.absoluteString)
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
                case .code, .pictures, .recordings, .page, .unfinishedPage, .surface, .unfinishedSurface, .diagram,
                    .unfinishedDiagram, .browser, .rule:
                    break
                }
            }
        }
        walk(blocks, isInside: false)
        return links
    }

    /// Only on GitHub it says what is meant: which lines, or which comment.
    private static func withoutFragment(_ url: URL) -> URL? {
        guard let fragment = url.fragment() else { return url }
        let isMeant = /^(?:L\d|issuecomment-\d|discussion_r\d|r\d|pullrequestreview-\d)/
        if url.host()?.lowercased() == "github.com", fragment.contains(isMeant) { return url }
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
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

/// How a pull request stands by now. That's newer than its card, but says nothing of
/// drafts and not always whether it's in the merge queue.
struct PullState: Equatable, Sendable {
    let state: PullRequest.State
    /// Nil from an older plugin, or if it can't tell.
    let inMergeQueue: Bool?

    /// - Parameter known: what the card or the board says.
    func sign(knowing known: GitHubSign?) -> GitHubSign {
        guard state == .open else { return GitHubSign(state) }
        if inMergeQueue ?? (known == .pullQueued) { return .pullQueued }
        return known == .pullDraft ? .pullDraft : .pull
    }
}
