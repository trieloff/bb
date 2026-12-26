#if os(iOS)
    import Foundation
    import Testing

    @testable import BBVision

    /// What the iPhone tells its watch.
    struct WatchHandoverTests {
        @Test func handsOverOnlyWhenAsked() throws {
            let handover = Handover(
                server: ServerProfile(
                    id: "a", label: "Bee",
                    serverURL: try #require(URL(string: "https://bee.example.test")), mode: .connect),
                credential: "device-secret")
            #expect(WatchHandover.answer(to: [:], with: handover).isEmpty)
            let answer = WatchHandover.answer(to: [Handover.askKey: true], with: handover)
            let data = try #require(answer[Handover.answerKey] as? Data)
            #expect(try JSONDecoder().decode(Handover.self, from: data) == handover)
        }

        @Test func saysSoWhenItHasNoServer() throws {
            let answer = WatchHandover.answer(to: [Handover.askKey: true], with: Handover())
            let data = try #require(answer[Handover.answerKey] as? Data)
            #expect(try JSONDecoder().decode(Handover.self, from: data) == Handover())
        }
    }
#endif
