import Foundation
import Testing
import UIKit
import WebKit

@testable import BBVision

struct LinkPreviewTests {
    private func read(_ json: String) throws -> LinkPreviews.Preview {
        try JSONDecoder().decode(LinkPreviews.Preview.self, from: Data(json.utf8))
    }

    @Test func readsWhatOlderPluginsSay() throws {
        let preview = try read(
            """
            {"url": "https://example.com/a", "domain": "example.com", "title": "A page", "description": null,
             "kind": "page", "image": null, "favicon": null, "publishedAt": null}
            """)
        #expect(preview.isPage && preview.github == nil && preview.post == nil && preview.refreshAfter == nil)
    }

    @Test func readsWhatItDoesNotKnow() throws {
        let preview = try read(
            """
            {"domain": "github.com", "title": "Something", "kind": "github", "post": 7, "refreshAfter": "soon",
             "github": {"type": "discussion", "repo": "example/shop", "number": 3, "state": "answered"}}
            """)
        #expect(preview.post == nil && preview.refreshAfter == nil && !preview.isPage)
        let github = try #require(preview.github)
        #expect(github.standing == nil && github.sign == nil && github.place == "shop #3")
    }

    @Test func saysAPullRequestInOneSentence() throws {
        let preview = try read(
            """
            {"domain": "github.com", "title": "Keep coupons", "kind": "github", "author": "mira", "refreshAfter": 60,
             "github": {"type": "pull", "repo": "example/shop", "number": 215, "state": "draft", "checks": "pending",
              "additions": 128, "deletions": 34, "comments": 1, "labels": [{"name": "bug", "color": "d73a4a"}]}}
            """)
        let github = try #require(preview.github)
        #expect(github.sign == .pullDraft && preview.refreshAfter == 60)
        #expect(
            github.sentence(preview.title, by: preview.author)
                == "Pull request 215 in shop: Keep coupons, draft, checks running, 128 lines added, 34 removed, "
                + "1 comment, by mira")
    }

    @Test(arguments: [
        ("pull", "open", "", GitHubSign.pull, "open"),
        ("pull", "open", #","inMergeQueue":null"#, .pull, "open"),
        ("pull", "open", #","inMergeQueue":true"#, .pullQueued, "in the merge queue"),
        ("pull", "merged", #","inMergeQueue":false"#, .pullMerged, "merged"),
        ("pull", "closed", "", .pullClosed, "closed"),
        ("issue", "open", "", .issue, "open"),
        ("issue", "completed", "", .issueCompleted, "closed as completed"),
        ("issue", "not-planned", "", .issueUnplanned, "closed as not planned"),
    ])
    func hasGitHubsSign(type: String, state: String, more: String, sign: GitHubSign, spoken: String) throws {
        let github = try #require(
            try read(
                """
                {"domain": "github.com", "title": "Cart", "kind": "github",
                 "github": {"type": "\(type)", "repo": "example/shop", "number": 5, "state": "\(state)"\(more)}}
                """
            ).github)
        #expect(github.sign == sign)
        #expect(github.sentence("Cart", by: nil).hasSuffix("5 in shop: Cart, \(spoken)"))
    }

    @Test func offersWhatAPullRequestCanStillBe() {
        let offered = PullRequestLink.Action.offered
        #expect(offered(nil) == [.close, .merge] && offered(.pullDraft) == [.close, .merge])
        #expect(offered(.pullQueued) == [.close] && offered(.pullMerged).isEmpty)
    }

    /// What's asked for each minute doesn't know everything the card does.
    @Test func keepsWhatOnlyTheCardKnows() {
        func sign(_ state: PullRequest.State, _ inMergeQueue: Bool?, _ known: GitHubSign?) -> GitHubSign {
            PullState(state: state, inMergeQueue: inMergeQueue).sign(knowing: known)
        }
        #expect(sign(.open, nil, .pullDraft) == .pullDraft && sign(.open, nil, .pullQueued) == .pullQueued)
        #expect(sign(.open, false, .pullQueued) == .pull && sign(.open, true, .pull) == .pullQueued)
        #expect(sign(.merged, nil, .pullQueued) == .pullMerged && sign(.open, nil, nil) == .pull)
    }

    @Test func saysAPostInOneSentence() throws {
        let preview = try read(
            """
            {"domain": "x.com", "title": "Mira", "kind": "tweet", "publishedAt": "2026-05-04T09:30:00.000Z",
             "post": {"name": "Mira", "handle": "@mira", "text": "Done.", "media": "photo",
              "quote": {"name": "Jon", "handle": null, "text": "When?"}}}
            """)
        #expect(preview.post?.sentence == "Mira on X: Done., quoting Jon: When?, with a photo")
        #expect(preview.published == Date(timeIntervalSince1970: 1_777_887_000))
    }

    /// The rest of the address stays here.
    @Test(arguments: [
        ("https://example.com/login?token=abc#x", "https://example.com/"),
        ("http://example.com:8080", "http://example.com:8080/"),
        ("https://me:secret@example.com/a", nil), ("http://localhost:3000/a", nil),
        ("http://192.168.0.7/a", nil), ("about:blank", nil),
    ])
    func asksForTheIconBySiteAlone(address: String, site: String?) throws {
        #expect(LinkPreviews.site(of: try #require(URL(string: address)))?.absoluteString == site)
    }

    @Test(arguments: ["2026-05-04T09:30:00Z", "2026-05-04T09:30:00.000Z"])
    func readsDates(text: String) {
        #expect(LinkPreviews.Preview.date(text) == Date(timeIntervalSince1970: 1_777_887_000))
    }

    @Test(arguments: [
        ("https://github.com/example/shop/blob/main/a.ts#L4-L9", true),
        ("https://github.com/example/shop/issues/7#issuecomment-12", true),
        ("https://github.com/example/shop#readme", false), ("https://example.com/a#L4", false),
    ])
    func keepsWhatIsMeantOnGitHub(address: String, keeps: Bool) throws {
        let link = try #require(MessageText("See \(address) for it").links.first)
        #expect((link.url.fragment() != nil) == keeps)
    }

    @Test(arguments: [
        ("https://github.com/example/shop/pull/7", false), ("https://github.com/example/shop/pull/7/files", false),
        ("https://github.com/example/shop/pull/7#discussion_r12", true),
        ("https://github.com/example/shop/pull/7/commits/4f2a91c", true),
    ])
    func knowsPartsOfPullRequests(address: String, isPart: Bool) throws {
        let url = try #require(URL(string: address))
        let pull = try #require(PullRequestLink(url))
        #expect(pull.isOnlyPart == isPart)
    }

    @Test(arguments: [
        ("https://x.com/a/status/1", true), ("https://mobile.twitter.com/a", true),
        ("https://www.npmjs.com/package/a", true), ("https://developer.apple.com/documentation/swiftui", true),
        ("https://developer.apple.com/news", false), ("https://example.com/x.com", false),
    ])
    func takesNoPictureOfWhatIsKnownBetter(address: String, isKnown: Bool) throws {
        #expect(LinkPreviews.isBetterRead(try #require(URL(string: address))) == isKnown)
    }
}

@MainActor
struct PostShotTests {
    private static let photo = "<img src='\(drawn)' width='300' height='150'>"
    /// Its left half is red, the other black.
    private static let drawn =
        "data:image/svg+xml,<svg xmlns=%22http://www.w3.org/2000/svg%22 width=%22300%22 height=%22150%22 "
        + "viewBox=%220 0 300 150%22 preserveAspectRatio=%22none%22><rect width=%22300%22 height=%22150%22/>"
        + "<rect width=%22150%22 height=%22150%22 fill=%22red%22/></svg>"

    private static func face(_ name: String) -> String {
        "<b data-testid='UserAvatar-Container-\(name)'><img src='\(drawn)' width='48' height='48'></b>"
    }

    private func shot(_ html: String, within limit: Duration = .seconds(3)) async throws -> PageCamera.PostShot? {
        let page = try await ScriptedPage(html)
        return await PageCamera.postShot(of: page.webView, atMost: limit)
    }

    private func isRed(_ image: UIImage, at share: Double) throws -> Bool {
        let pixels = try #require(image.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(
            CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let (width, height) = (Double(pixels.width), Double(pixels.height))
        context.draw(pixels, in: CGRect(x: -width * share, y: -height / 2, width: width, height: height))
        #expect(pixel[1] < 60 && pixel[2] < 60, "There's something else")
        return pixel[0] > 180
    }

    @Test func cutsOutThePhotoAndTheFace() async throws {
        let words = "<p data-testid='tweetText'>Done.</p>"
        let taken = try await shot(
            "<article>\(Self.face("mira"))\(words)\(Self.photo)</article>", within: .seconds(120))
        let shot = try #require(taken)
        #expect(abs(shot.photo.size.width / shot.photo.size.height - 298.0 / 148) < 0.05, "\(shot.photo.size)")
        let face = try #require(shot.face)
        for picture in [shot.photo, face] {
            #expect(try isRed(picture, at: 0.02) && !isRed(picture, at: 0.98), "It's a wrong part")
        }
        #expect(try isRed(shot.photo, at: 0.45) && !isRed(shot.photo, at: 0.55), "It's shifted")
    }

    @Test func cutsRightWhereAPageSaysNoWidth() async throws {
        // X hides the edges of a tall one.
        let photo = "<div style='overflow: hidden; width: 300px; height: 130px'><div style='margin-top: -20px'>"
        let post = "\(Self.face("mira"))<p>Done.</p>\(photo)\(Self.photo)</div></div>"
        let html = "<!doctype html><head></head><article>\(post)</article>"
        let turn = await PageTurn()
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 550, height: 1200))
        let staged = try Staged(view)
        view.loadHTMLString(html, baseURL: nil)
        let taken = await PageCamera.postShot(of: view, atMost: .seconds(120))
        withExtendedLifetime((staged, turn)) {}
        let shot = try #require(taken)
        #expect(abs(shot.photo.size.width - 298) < 2, "\(shot.photo.size)")
        #expect(abs(shot.photo.size.height - 128) < 2, "\(shot.photo.size)")
        #expect(try isRed(shot.photo, at: 0.45) && !isRed(shot.photo, at: 0.55), "It's shifted")
    }

    @Test func takesTheStillOfAVideoWithoutWhatIsOnIt() async throws {
        let button = "<b role='button' style='position: absolute; top: 0; left: 0'>Watch</b>"
        let video = "<div data-testid='videoComponent' style='position: relative'>\(Self.photo)\(button)</div>"
        let page = try await ScriptedPage("<article>\(Self.face("mira"))\(video)</article>")
        let taken = await PageCamera.postShot(of: page.webView, atMost: .seconds(120))
        let shot = try #require(taken)
        #expect(shot.isVideo)
        let look = "result = getComputedStyle(document.querySelector('[role]')).visibility"
        #expect(try await page.run(look) == "hidden")
    }

    @Test func leavesThePhotoOfAQuotedPost() async throws {
        let quoted = "<div role='link'>\(Self.face("jon"))\(Self.photo)</div>"
        #expect(try await shot("<article>\(Self.face("mira"))<p>Look</p>\(quoted)</article>") == nil)
    }

    @Test func hasNoneOfAPostThatIsGone() async throws {
        #expect(try await shot("<p>Not found</p>") == nil)
    }

    @Test func knowsWhereXShowsAPost() throws {
        let post = try #require(URL(string: "https://x.com/mira/status/1002?s=20"))
        let page = "https://platform.twitter.com/embed/Tweet.html?id=1002&dnt=true&hideThread=true&theme=dark"
        #expect(PageCamera.embed(of: post, isDark: true)?.absoluteString == page)
        #expect(PageCamera.embed(of: try #require(URL(string: "https://x.com/mira"))) == nil)
    }
}

@MainActor
struct PageLookTests {
    nonisolated private static let words = "<h1>Contrast, measured</h1><p>All 38 pages in both themes, and how they compare.</p>"

    nonisolated private static func banner(_ place: String, _ text: String) -> String {
        "<div class='banner' style='position: fixed; background: white; \(place)'>\(text)</div>"
    }

    /// Small or over all of it, also where the page is dimmed, blurred and held still meanwhile.
    @Test(arguments: [
        words + banner("bottom: 0; left: 0; right: 0; height: 160px", "We use cookies <button>OK</button>"),
        words + banner("inset: 0", "We use cookies <button>OK</button>"),
        "<style>body { position: fixed; overflow: hidden } main { filter: blur(4px) }</style><main>\(words)</main>"
            + "<div style='position: fixed; inset: 0; background: #0008'>"
            + banner("inset: 100px 20px", "We value your privacy") + "</div>",
    ])
    func looksBehindABannerForConsent(html: String) async throws {
        let page = try await ScriptedPage(html + "<script>document.onclick = () => { document.title = 'Clicked' }</script>")
        let first = try #require(await PageCamera.look(at: page.webView))
        #expect(first.isGood, "\(first)")
        #expect(await PageCamera.look(at: page.webView) == first, "It doesn't settle")
        #expect(try await page.run("result = document.querySelector('.banner').checkVisibility()") == "false")
        let blur = "const main = document.querySelector('main'); result = main ? getComputedStyle(main).filter : 'none'"
        #expect(try await page.run(blur) == "none")
        #expect(page.webView.title != "Clicked")
    }

    private func look(_ html: String) async throws -> PageCamera.Look {
        let page = try await ScriptedPage(html)
        let look = await PageCamera.look(at: page.webView)
        return try #require(look)
    }

    @Test func takesAPageThatIsThere() async throws {
        let look = try await look("<header style='position: fixed; top: 0'>Example · Sign in</header>" + Self.words)
        #expect(look.isGood, "\(look)")
    }

    @Test func waitsForWhatIsLoading() async throws {
        #expect(try await look(Self.words + "<p aria-busy='true'>More</p>").isLoading)
        #expect(try await look("<header>News</header><p style='height: 40px; background: #ccc'></p>").isPoor)
    }

    @Test(arguments: [
        words + "<input type='password'>",
        banner("inset: 0", "We use cookies"),
        words + banner("inset: 0", "Sign in to go on. By that you accept our privacy policy."),
        words + banner("bottom: 0; left: 0; right: 0; height: 160px", "Cookies <input type='email'>"),
        "<h1>Just a moment…</h1><p>Checking your browser before you go on to the page you want.</p>",
        "<h1>Sign in</h1><p>To see this page, sign in with the account you have at Example.</p>",
    ])
    func refusesWalls(html: String) async throws {
        #expect(try await look(html).isWall)
    }
}

/// Knows nothing of a page, for the camera to have a look.
private final class NoPreviewStub: URLProtocol, @unchecked Sendable {
    static let host = "previews.example.test"

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"ok":true,"result":{"preview":null,"reason":"no-metadata"}}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// What's kept of a try to take a picture, and what's tried again.
@MainActor
struct PictureTriesTests {
    private final class Camera: TakesPagePictures {
        var outcomes: [PageCamera.Outcome<PageCamera.Shot>]
        private(set) var tries = 0
        private(set) var waits = 0
        /// Whether the app comes back.
        var returns = true

        init(_ outcomes: PageCamera.Outcome<PageCamera.Shot>...) { self.outcomes = outcomes }

        func shoot(_ url: URL, width: Double) async -> PageCamera.Outcome<PageCamera.Shot> {
            tries += 1
            return outcomes.removeFirst()
        }

        func shootPost(_ url: URL) async -> PageCamera.Outcome<PageCamera.PostShot> { .nothing }

        func comesIntoView() async {
            waits += 1
            if !returns { try? await Task.sleep(for: .seconds(600)) }
        }
    }

    private let url = URL(string: "https://example.com/status")!
    private static let shot = PageCamera.Outcome.shot(PageCamera.Shot(image: UIImage(), title: "Status"))

    private func session() -> ServerSession {
        URLProtocol.registerClass(NoPreviewStub.self)
        let model = AppModel(
            defaults: UserDefaults(suiteName: "PictureTriesTests")!,
            credentials: CredentialStore(service: "PictureTriesTests"))
        return model.session(
            for: ServerProfile(
                id: "p", label: "P", serverURL: URL(string: "http://\(NoPreviewStub.host)")!, mode: .direct))
    }

    @Test func triesAgainOnceTheAppIsBack() async {
        let camera = Camera(.hidden, .hidden, Self.shot)
        let previews = LinkPreviews(camera: camera)
        #expect(await previews.picture(ofPage: url) != nil)
        #expect(camera.tries == 3 && camera.waits == 2 && previews.blanks.isEmpty)
    }

    @Test func asksAgainForAPageWithoutAPreview() async {
        let camera = Camera(.hidden, Self.shot)
        let previews = LinkPreviews(camera: camera)
        await previews.load(url, session())
        #expect(previews.preview(of: url)?.title == "Status" && camera.waits == 1)
    }

    /// Its card is gone by then.
    @Test func leavesAPageNobodyWaitsFor() async {
        let camera = Camera(.hidden)
        camera.returns = false
        let previews = LinkPreviews(camera: camera)
        let session = session()
        let card = Task { await previews.load(url, session) }
        #expect(await soon { camera.waits == 1 })
        card.cancel()
        await card.value
        #expect(previews.answers[url] == nil && previews.blanks.isEmpty && camera.tries == 1)
    }

    @Test func leavesWhatCouldNotBeSeenAloneForAWhile() async {
        let camera = Camera(.missed, Self.shot)
        let previews = LinkPreviews(camera: camera)
        let session = session()
        let start = Date.now
        previews.now = { start }
        await previews.load(url, session)
        await previews.prepare(session)
        await previews.load(url, session)
        #expect(previews.answers[url] == LinkPreviews.Answer.none && previews.blanks == [url] && camera.tries == 1)
        previews.now = { start + 301 }
        // Another thread opens.
        await previews.prepare(session)
        await previews.load(url, session)
        #expect(previews.preview(of: url) != nil && previews.blanks.isEmpty && camera.tries == 2)
    }

    @Test func keepsWhatThePageSaid() async {
        let camera = Camera(.nothing)
        let previews = LinkPreviews(camera: camera)
        let start = Date.now
        previews.now = { start }
        await previews.load(url, session())
        previews.now = { start + 9000 }
        #expect(await previews.picture(ofPage: url) == nil)
        #expect(previews.answers[url] == LinkPreviews.Answer.none && previews.blanks == [url] && camera.tries == 1)
    }

    @Test func takesNoneWithoutAWindow() async {
        let outcome = await PageCamera(window: { nil }).shoot(url, width: 100)
        #expect({ if case .hidden = outcome { true } else { false } }())
    }
}
