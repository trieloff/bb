import Foundation
import Testing

@testable import BBVision

/// What the app tells the Mac's sender, and when.
@MainActor
final class PushHandoverTests {
    @MainActor
    private final class Server {
        var id: String
        var heard: [String] = []
        var isAway = false
        /// One that knows of no kinds.
        var isOld = false

        init(_ id: String) { self.id = id }

        var desk: PushHandover.Desk {
            PushHandover.Desk(
                server: id,
                register: { registration in
                    if await self.isOld, registration.kind != nil { throw ServerLink.Failure.status(400) }
                    let kind = registration.kind.map { " \($0)" } ?? ""
                    try await self.hear("register \(registration.start ?? "-") \(registration.activity ?? "-")\(kind)")
                },
                forget: { try await self.hear("forget \($0)") })
        }

        private func hear(_ words: String) throws {
            if isAway { throw ServerLink.Failure.status(404) }
            heard.append(words)
        }
    }

    private let name = "PushHandoverTests-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var server: Server? = Server("one")
    private var start: String? = "s1"
    private var activity: String?
    private var kind: String?

    init() throws { defaults = try #require(UserDefaults(suiteName: name)) }

    deinit { UserDefaults().removePersistentDomain(forName: name) }

    private func handover() -> PushHandover {
        PushHandover(
            defaults: defaults, desk: { self.server?.desk },
            tokens: {
                self.server.map {
                    PushRegistration(
                        device: "phone", app: "app.example.bbvision", environment: "production",
                        server: $0.id, kind: self.kind, start: self.start, activity: self.activity)
                }
            })
    }

    @Test func writesWhatTheServerReads() throws {
        let file = AppFiles.folder.appending(path: "push/samples/registration.json")
        let sample = try Data(contentsOf: file)
        let registration = try JSONDecoder().decode(PushRegistration.self, from: sample)
        #expect(registration.activity == nil && registration.widgets?.count == 64)
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(registration))
        let expected = try JSONSerialization.jsonObject(with: sample)
        #expect(written as? NSDictionary == expected as? NSDictionary, "Also what there isn't")
        #expect(Data([0, 0xab, 0x0c]).hexadecimal == "00ab0c")
    }

    @Test func tellsOnlyWhatIsNew() async throws {
        let server = try #require(server)
        await handover().handOver(at: now)
        await handover().handOver(at: now + 60)
        #expect(server.heard == ["register s1 -"], "Also after the app was closed")
        activity = "a1"
        await handover().handOver(at: now + 120)
        #expect(server.heard.last == "register s1 a1")
        await handover().handOver(at: now + 120 + PushHandover.renewal)
        #expect(server.heard.count == 3, "Once a day, or the server forgets it")
    }

    @Test func triesAgainWhenTheServerDidNotAnswer() async throws {
        let server = try #require(server)
        server.isAway = true
        await handover().handOver(at: now)
        #expect(handover().said == nil)
        server.isAway = false
        await handover().handOver(at: now + 1)
        #expect(server.heard == ["register s1 -"])
    }

    /// Pushes that stop would be worse than a number that's too high.
    @Test func registersWithAnOlderPluginAsBefore() async throws {
        let server = try #require(server)
        kind = "ipad"
        server.isOld = true
        await handover().handOver(at: now)
        await handover().handOver(at: now + 60)
        #expect(server.heard == ["register s1 -"], "Once, and without what it doesn't know")
        server.isOld = false
        await handover().handOver(at: now + PushHandover.renewal)
        #expect(server.heard.last == "register s1 - ipad")
        // One that's away isn't asked twice.
        server.isAway = true
        await handover().handOver(at: now + 3 * PushHandover.renewal)
        #expect(server.heard.count == 2)
    }

    @Test func isForgottenOnceNothingIsWanted() async throws {
        let server = try #require(server)
        await handover().handOver(at: now)
        start = nil
        await handover().handOver(at: now + 1)
        await handover().handOver(at: now + 2)
        #expect(server.heard == ["register s1 -", "forget phone"])
    }

    @Test func saysNothingWhereThereWasNeverAToken() async throws {
        start = nil
        await handover().handOver(at: now)
        #expect(server?.heard.isEmpty == true)
    }

    @Test func leavesTheServerItWasAt() async throws {
        let old = try #require(server)
        let handover = handover()
        await handover.handOver(at: now)
        let next = Server("two")
        server = next
        await handover.handOver(at: now + 1)
        #expect(old.heard == ["register s1 -", "forget phone"])
        #expect(next.heard == ["register s1 -"])
        server = nil
        await handover.handOver(at: now + 2)
        #expect(next.heard.last == "forget phone" && handover.said == nil)
    }
}
