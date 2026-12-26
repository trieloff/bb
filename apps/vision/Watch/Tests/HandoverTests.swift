import Foundation
import Testing

@testable import BBVisionWatch

/// What the iPhone hands over, and what the watch makes of it.
@MainActor
@Suite(.serialized)
struct HandoverTests {
    private func server(_ id: String, mode: ServerProfile.Mode = .connect) throws -> ServerProfile {
        ServerProfile(
            id: id, label: "Bee", serverURL: try #require(URL(string: "https://bee.example.test")),
            mode: mode)
    }

    @Test func tellsAnotherPairingByItsMark() throws {
        let one = Handover(server: try server("a"), credential: "first")
        var other = one
        other.credential = "second"
        #expect(one.mark == Handover(server: try server("a"), credential: "first").mark)
        #expect(one.mark != other.mark)
        #expect(Handover().mark == "none")
        #expect(!one.mark.contains("first"))
    }

    @Test func keepsTheWayInUntilTheIPhoneHasNone() throws {
        let credentials = CredentialStore(service: "handover-\(UUID().uuidString)")
        let before = AppGroup.server
        defer { AppGroup.server = before }
        AppGroup.server = nil
        let kept = Kept(folder: .temporaryDirectory.appending(path: "handover-\(UUID().uuidString)"))
        let line = PhoneLine(kept: kept, credentials: credentials)
        var changes = 0
        line.onChange = { changes += 1 }

        let first = Handover(server: try server("a"), credential: "first")
        line.take(first)
        #expect(Handover.current(credentials) == first)
        kept.write(Data("{}".utf8), as: .queue)
        line.take(first)
        #expect(changes == 1, "The same again changes nothing")
        #expect(kept.read(.queue) != nil)

        let second = Handover(server: try server("b"), credential: "second")
        line.take(second)
        #expect(credentials.read("a") == nil)
        #expect(credentials.read("b") == "second")
        #expect(kept.read(.queue) == nil, "What the last server said is gone with it")

        line.take(Handover())
        #expect(credentials.read("b") == nil)
        #expect(AppGroup.server == nil)
        #expect(changes == 3)
    }
}
