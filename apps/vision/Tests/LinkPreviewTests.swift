import Foundation
import Testing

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
        #expect(github.standing == nil && github.pull == nil && github.place == "shop #3")
    }

    @Test func saysAPullRequestInOneSentence() throws {
        let preview = try read(
            """
            {"domain": "github.com", "title": "Keep coupons", "kind": "github", "author": "mira", "refreshAfter": 60,
             "github": {"type": "pull", "repo": "example/shop", "number": 215, "state": "draft", "checks": "pending",
              "additions": 128, "deletions": 34, "comments": 1, "labels": [{"name": "bug", "color": "d73a4a"}]}}
            """)
        let github = try #require(preview.github)
        #expect(github.pull == .draft && preview.refreshAfter == 60)
        #expect(
            github.sentence(preview.title, by: preview.author)
                == "Pull request 215 in shop: Keep coupons, draft, checks running, 128 lines added, 34 removed, "
                + "1 comment, by mira")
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
    private static let photo = "<img src='\(drawn("red"))' width='300' height='150'>"

    private static func drawn(_ colour: String) -> String {
        "data:image/svg+xml,<svg xmlns=%22http://www.w3.org/2000/svg%22 width=%22300%22 height=%22150%22>"
            + "<rect width=%22300%22 height=%22150%22/>"
            + "<rect width=%22150%22 height=%22150%22 fill=%22\(colour)%22/></svg>"
    }

    private static func face(_ name: String) -> String {
        "<b data-testid='UserAvatar-Container-\(name)'><img src='\(drawn("blue"))' width='48' height='48'></b>"
    }

    private func shot(_ html: String) async throws -> PageCamera.PostShot? {
        let page = try await ScriptedPage(html)
        return await PageCamera.postShot(of: page.webView, width: 200, atMost: .seconds(3))
    }

    @Test func cutsOutThePhotoAndTheFace() async throws {
        let words = "<p data-testid='tweetText'>Done.</p>"
        let taken = try await shot("<article>\(Self.face("mira"))\(words)\(Self.photo)</article>")
        let shot = try #require(taken)
        #expect(abs(shot.photo.size.width / shot.photo.size.height - 298.0 / 148) < 0.05, "\(shot.photo.size)")
        #expect(shot.face != nil)
    }

    @Test func takesTheStillOfAVideoWithoutWhatIsOnIt() async throws {
        let button = "<b role='button' style='position: absolute; top: 0; left: 0'>Watch</b>"
        let video = "<div data-testid='videoComponent' style='position: relative'>\(Self.photo)\(button)</div>"
        let page = try await ScriptedPage("<article>\(Self.face("mira"))\(video)</article>")
        let taken = await PageCamera.postShot(of: page.webView, width: 200, atMost: .seconds(3))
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
        words + "<div style='position: fixed; bottom: 0; left: 0; right: 0; height: 160px'>We use cookies</div>",
        "<h1>Just a moment…</h1><p>Checking your browser before you go on to the page you want.</p>",
        "<h1>Sign in</h1><p>To see this page, sign in with the account you have at Example.</p>",
    ])
    func refusesWalls(html: String) async throws {
        #expect(try await look(html).isWall)
    }
}
