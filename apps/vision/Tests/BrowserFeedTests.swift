import Foundation
import Synchronization
import Testing
import UIKit

@testable import BBVision

/// The browser an agent uses, as the plugin browser-automation tells what it shows.
@MainActor
struct BrowserFeedTests {
    private static let place = BrowserFeed.Place(server: "s", threadID: "thr_1", session: "one")
    private static let pace = BrowserFeed.Pace(next: .zero, failure: .zero, patience: 3)

    private struct Asked: Decodable, Equatable { let threadId, sessionId, size: String; let afterSequence: Int }

    /// Says one after the other, and keeps what it was asked.
    private final class Plugin: Sendable {
        private let left: Mutex<[Result<String, ThreadBoard.RequestFailure>]>
        private let heard = Mutex<[Asked]>([])
        var asked: [Asked] { heard.withLock { $0 } }

        init(_ answers: [Result<String, ThreadBoard.RequestFailure>]) { left = Mutex(answers) }

        func send(_ request: ThreadBoard.Request) throws -> Data {
            #expect(request.path == "plugins/browser-automation/rpc/preview")
            let asked = try JSONDecoder().decode(Asked.self, from: request.body ?? Data())
            heard.withLock { $0.append(asked) }
            return Data(try left.withLock { $0.isEmpty ? .success(BrowserFeedTests.ended) : $0.removeFirst() }.get().utf8)
        }
    }

    private nonisolated static let ended = answer("stopped")

    private nonisolated static func answer(_ state: String = "ready", frame: String = "null") -> String {
        #"{"ok":true,"result":{"session":{"id":"one","state":"\#(state)","backend":"local"},"frame":\#(frame)}}"#
    }

    private static func frame(
        _ sequence: Int, width: Double, title: String = "The shop", path: String = "cart"
    ) -> String {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: width, height: 20), format: format)
            .jpegData(withCompressionQuality: 0.5) { $0.fill(CGRect(x: 0, y: 0, width: width, height: 20)) }
        return answer(
            frame: #"{"sequence":\#(sequence),"mimeType":"image/jpeg","data":"\#(picture.base64EncodedString())","width":1280,"height":720,"title":"\#(title)","url":"https://example.com/\#(path)"}"#)
    }

    private func follow(_ feed: BrowserFeed, _ plugin: Plugin, _ size: BrowserFeed.Size = .thumbnail) async {
        await feed.follow(size, pace: Self.pace) { try plugin.send($0) }
    }

    @Test func goesOnFromTheLastPictureAndKeepsItAtTheEnd() async {
        let plugin = Plugin([
            .success(Self.frame(4, width: 40)), .success(Self.answer()), .success(Self.frame(7, width: 60)),
        ])
        let feed = BrowserFeed(Self.place)
        await follow(feed, plugin, .full)
        #expect(plugin.asked.map(\.afterSequence) == [0, 4, 4, 7])
        #expect(plugin.asked[0] == Asked(threadId: "thr_1", sessionId: "one", size: "full", afterSequence: 0))
        #expect(feed.phase == .ended && feed.frame?.sequence == 7)
        #expect(feed.frame?.name == "The shop" && feed.frame?.host == "example.com")
        // As high as with the first, or what's below would move.
        #expect(feed.shape == 2)
        // One that's gone doesn't come back.
        await follow(feed, plugin)
        #expect(plugin.asked.count == 4)
    }

    @Test func keepsThePagesBefore() async {
        let pages = ["", "list", "list#end", "list?page=2", "item", "cart", "list?page=2"]
        let plugin = Plugin(pages.enumerated().map { .success(Self.frame($0.offset + 1, width: 40, path: $0.element)) })
        let feed = BrowserFeed(Self.place, memory: 3)
        await follow(feed, plugin)
        #expect(feed.frame?.url == "https://example.com/list?page=2")
        // Of one page the last picture, and none of the one that's on show.
        #expect(feed.earlier.map(\.url) == ["cart", "item", "list#end"].map { "https://example.com/\($0)" })
        #expect(feed.earlier.map(\.sequence) == [6, 5, 3])
    }

    @Test func givesUpUntilSomebodyLooksAgain() async {
        let feed = BrowserFeed(Self.place)
        let fault = Result<String, ThreadBoard.RequestFailure>.failure(.init(status: 500))
        let plugin = Plugin([fault, fault, .success(Self.frame(1, width: 40)), fault, fault, fault])
        await follow(feed, plugin)
        #expect(plugin.asked.count == 6 && feed.phase == .unavailable && feed.frame != nil)
        await follow(feed, plugin)
        #expect(plugin.asked.count == 7 && feed.phase == .ended)
    }

    @Test func asksAPluginThatIsMissingOnlyOnce() async {
        let plugin = Plugin([.failure(.init(status: 404))])
        let feed = BrowserFeed(Self.place)
        await follow(feed, plugin)
        #expect(plugin.asked.count == 1 && feed.phase == .unavailable)
    }

    @Test func namesAPageOnlyByItsOwnTitle() {
        func name(_ title: String) -> String? {
            BrowserFeed.Frame(sequence: 1, picture: UIImage(), title: title, url: "https://example.com/").name
        }
        #expect(name(" Cart ") == "Cart")
        #expect(name("") == nil && name("https://example.com/") == nil)
    }
}
