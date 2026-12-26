import Foundation
import Testing

@testable import BBVisionWatch

@MainActor
private final class FakeEar: Ear {
    var failure: (any Error)?
    /// The system asks the person first.
    var asks = Duration.zero
    private(set) var log: [String] = []

    func start(onLevel: @escaping @MainActor (Double) -> Void) async throws {
        log.append("start")
        try? await Task.sleep(for: asks)
        if let failure { throw failure }
        for level in 1...90 { onLevel(Double(level) / 90) }
    }

    func finish() throws -> Data {
        log.append("finish")
        return Data("sound".utf8)
    }

    func discard() { log.append("discard") }
}

@MainActor
struct WristVoiceTests {
    @MainActor
    private final class Room {
        var said: [String] = []
        var failures: [String] = []
    }

    private func voice(
        _ ear: FakeEar, _ room: Room,
        write: @escaping @MainActor (Data) async throws -> String = { _ in " Rather blue " }
    ) -> WristVoice {
        let voice = WristVoice(ear: ear)
        voice.write = write
        voice.fail = { room.failures.append($0) }
        return voice
    }

    private func talk(_ room: Room, isHeld: Bool = false) -> WristVoice.Talk {
        .init(id: "a", name: "Harbor", isHeld: isHeld) { room.said.append($0) }
    }

    private let aWhile = Duration.milliseconds(450)

    @Test func handsOnWhatWasUnderstood() async throws {
        let (ear, room) = (FakeEar(), Room())
        let voice = voice(ear, room)
        await voice.begin(talk(room))
        #expect(voice.open?.name == "Harbor")
        #expect(voice.levels.count == WristVoice.bars && voice.levels.last == 1)
        try await Task.sleep(for: aWhile)
        await voice.finish()
        #expect(room.said == ["Rather blue"])
        #expect(voice.talk == nil)
        #expect(ear.log == ["start", "finish"])
    }

    @Test func dropsWhatIsTooShortToBeAWord() async {
        let (ear, room) = (FakeEar(), Room())
        let voice = voice(ear, room)
        await voice.begin(talk(room, isHeld: true))
        #expect(voice.open == nil, "Its button stays in view")
        await voice.finish()
        #expect(room.said.isEmpty && room.failures.isEmpty)
        #expect(ear.log == ["start", "discard"])
    }

    @Test func stopsWhenThePersonIsGoneBeforeItBegan() async throws {
        let (ear, room) = (FakeEar(), Room())
        ear.asks = .milliseconds(100)
        let voice = voice(ear, room)
        async let beginning: Void = voice.begin(talk(room, isHeld: true))
        try await Task.sleep(for: .milliseconds(30))
        await voice.finish()
        await beginning
        #expect(voice.talk == nil)
        #expect(ear.log.last == "discard", "The microphone is off")
        #expect(room.said.isEmpty)
    }

    @Test func saysNothingAfterItWasCancelled() async throws {
        let (ear, room) = (FakeEar(), Room())
        let voice = voice(ear, room) { _ in
            try? await Task.sleep(for: .milliseconds(150))
            return "Too late"
        }
        await voice.begin(talk(room))
        try await Task.sleep(for: aWhile)
        async let finishing: Void = voice.finish()
        try await Task.sleep(for: .milliseconds(30))
        #expect(voice.stage == .writing)
        voice.cancel()
        await finishing
        #expect(room.said.isEmpty && room.failures.isEmpty)
    }

    @Test func saysWhyNothingCameOfIt() async throws {
        let (ear, room) = (FakeEar(), Room())
        ear.failure = VoiceRecorder.Failure.denied
        await voice(ear, room).begin(talk(room))
        ear.failure = nil
        for hasVoice in [true, false] {
            let voice = voice(ear, room) { _ in
                guard hasVoice else { throw ServerLink.Failure.status(501) }
                return " "
            }
            await voice.begin(talk(room))
            try await Task.sleep(for: aWhile)
            await voice.finish()
            #expect(voice.talk == nil)
        }
        #expect(
            room.failures == [
                "Microphone permission denied", "Nothing was understood.",
                "bb isn’t set up for voice.",
            ])
        #expect(room.said.isEmpty)
    }
}
