import Foundation
import Testing
import UIKit

@testable import BBVision

/// A server that gives threads their colours, or an older one that doesn't.
private final class CoverStub: URLProtocol, @unchecked Sendable {
    static let host = "covers.example.test"
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: Int]?
    nonisolated(unsafe) private static var open: [String] = []
    nonisolated(unsafe) private static var calls: [[String]] = []

    /// - Parameter known: the hues of all threads; nil for a server without the plugin.
    static func have(_ known: [String: Int]?, open: [String]) {
        lock.withLock { (Self.known, Self.open, calls) = (known, open, []) }
    }
    /// The threads each call named.
    static var asked: [[String]] { lock.withLock { calls } }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let stream = request.httpBodyStream
        stream?.open()
        var body = request.httpBody ?? Data()
        var part = [UInt8](repeating: 0, count: 4096)
        while let stream, case let count = stream.read(&part, maxLength: part.count), count > 0 {
            body.append(contentsOf: part.prefix(count))
        }
        let input = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        let ids = (input?["threadIds"] ?? (input?["input"] as? [String: Any])?["threadIds"]) as? [String]
        let covers = Self.lock.withLock { () -> [String]? in
            Self.calls.append(ids?.sorted() ?? [])
            return Self.known.map { known in
                (ids ?? Self.open).compactMap { id in
                    known[id].map {
                        #"{"threadId":"\#(id)","hue":\#($0),"hueFrom":"name","pictures":[],"total":0}"#
                    }
                }
            }
        }
        let answer = covers.map { #"{"result":{"covers":[\#($0.joined(separator: ","))]}}"# } ?? "{}"
        let response = HTTPURLResponse(
            url: request.url!, statusCode: covers == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// A thread's colour is the server's, and stays with it.
@MainActor
@Suite(.serialized)
struct ThreadCoversTests {
    private static let profile = "thread-covers-tests"
    private let covers = ThreadCovers()
    private let session = ServerSession(
        profile: ServerProfile(
            id: profile, label: "Covers", serverURL: URL(string: "http://\(CoverStub.host)")!,
            mode: .direct), credentials: CredentialStore(service: "ThreadCoversTests"),
        client: ConnectClient())

    init() {
        URLProtocol.registerClass(CoverStub.self)
        ThreadCovers.forget(Self.profile)
    }

    private func until(_ isSo: () -> Bool) async throws {
        for _ in 0..<300 where !isSo() { try await Task.sleep(for: .seconds(0.1)) }
        #expect(isSo())
    }

    @Test func asksForThoseOnShowInOneGo() async throws {
        CoverStub.have(["thr_open": 40, "thr_new": 90, "thr_old": 200], open: ["thr_open"])
        covers.attach(session)
        await covers.readAll()
        for id in ["thr_new", "thr_old", "thr_gone", "thr_new"] { covers.want(id) }
        try await until { covers.covers["thr_old"] != nil }
        #expect(covers.covers.mapValues(\.hue) == ["thr_open": 40, "thr_new": 90, "thr_old": 200])
        covers.want("thr_gone")
        try await Task.sleep(for: .seconds(0.3))
        #expect(CoverStub.asked == [[], ["thr_gone", "thr_new", "thr_old"]])
    }

    @Test func keepsTheColourOfASettledThread() async throws {
        CoverStub.have(["thr_a": 40, "thr_b": 90], open: ["thr_a", "thr_b"])
        covers.attach(session)
        await covers.readAll()
        CoverStub.have(["thr_a": 40, "thr_b": 90], open: ["thr_b"])
        // It's on the device a moment later.
        try await until {
            covers.attach(session)
            return covers.covers["thr_a"]?.hue == 40
        }
        await covers.readAll()
        #expect(covers.covers["thr_a"]?.hue == 40)
    }

    @Test func asksAServerWithoutThemForNone() async throws {
        CoverStub.have(nil, open: [])
        covers.attach(session)
        await covers.readAll()
        covers.want("thr_a")
        try await Task.sleep(for: .seconds(0.3))
        #expect(CoverStub.asked == [[]])
    }

    @Test func keepsAPictureThatTheAppFound() async throws {
        CoverStub.have(nil, open: [])
        covers.attach(session)
        await covers.readAll()
        let plain = Cover(threadID: "thr_a", name: "Garden", isAlone: true)
        await covers.learn(Self.picture, width: 60, height: 30, of: plain)
        let cover = try #require(covers.covers["thr_a"])
        #expect((cover.hue, cover.own.count) == (plain.hue, 1))
        let need = ThreadTile.Need(look: .picture(cover.own[0].hash), side: 24, scale: 2)
        #expect(covers.known(need) == nil)
        let thumbnail = try #require(await covers.thumbnail(need))
        #expect((thumbnail.size, thumbnail.scale) == (CGSize(width: 24, height: 24), 2))
        #expect(covers.known(need) === thumbnail)
        let gone = ThreadTile.Need(look: .picture("ab12"), side: 24, scale: 2)
        #expect(await covers.thumbnail(gone) == nil)
    }

    @Test func cutsAPictureForTheWidgets() throws {
        let small = try #require(Thumbnails.square(Self.picture))
        #expect(small.width == small.height && small.width <= 132)
        #expect(Thumbnails.square(Data("no picture".utf8)) == nil)
        #expect(Thumbnails.image("../server") == nil)
    }

    private static var picture: Data {
        UIGraphicsImageRenderer(size: CGSize(width: 60, height: 30)).pngData {
            UIColor.red.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 60, height: 30))
        }
    }

    /// In a conversation and in a mention.
    @Test func givesASignTheThreadsColour() {
        let colours = SkyColours(hue: 40)
        func standing(_ state: ThreadSummary.State, archivedAt: Date? = nil) -> ThreadSummary.Standing {
            var thread = ThreadSummary(
                id: "thr_a", projectID: "p", projectName: "Garden", title: "Beds", state: state,
                isUnread: false, isPinned: false, updatedAt: .now)
            thread.archivedAt = archivedAt
            return thread.standing(.settled, in: colours)
        }
        for state in [ThreadSummary.State.running, .unread, .idle] {
            #expect(standing(state).shade == colours.ink)
        }
        #expect(standing(.idle, archivedAt: .now).shade == colours.ink)
        #expect(standing(.needsYou).shade == .asking)
        #expect(standing(.failed).shade == .alarming)
    }

    @Test func tellsOnlyWhatWaitsForThePersonByColour() {
        let working = ThreadSummary.State.running.signOnTile
        #expect(working != nil && working?.shade == nil)
        #expect(ThreadSummary.State.unread.signOnTile == nil, "News is a dot beside the title")
        #expect(ThreadSummary.State.idle.signOnTile == nil)
        #expect(ThreadSummary.State.needsYou.signOnTile?.shade == .asking)
        #expect(ThreadSummary.State.failed.signOnTile?.shade == .alarming)
    }
}
