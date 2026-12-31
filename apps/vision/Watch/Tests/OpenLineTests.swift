import Foundation
import Testing

@testable import BBVisionWatch

@MainActor
private final class FakeSound: LineSound {
    var level = 0.0
    var remaining = 0.0
    let reserve = 0.4
    var hearsItself = false
    private(set) var log: [String] = []
    private(set) var hear: (Data) -> Void = { _ in }

    func start(
        onSound: @escaping @Sendable (Data) -> Void, onNews: @escaping @MainActor (String) -> Void
    ) async throws {
        log.append("start")
        hear = onSound
    }
    func begin(_ item: String) { log.append("begin \(item)") }
    func play(_ sound: Data) { log.append("play") }
    func hush() -> (item: String, seconds: Double)? { nil }
    func takeGaps() -> Playback.Gaps? { nil }
    func renew() async { log.append("renew") }
    func setMuted(_ isMuted: Bool) { log.append("muted \(isMuted)") }
    func stop() { log.append("stop") }
    func hum() { log.append("hum") }
    func ring() { log.append("ring") }
    func rest() { log.append("rest") }
}

@MainActor
struct OpenLineTests {
    private let sound = FakeSound()
    private let kept: UserDefaults

    init() throws {
        kept = try #require(UserDefaults(suiteName: "OpenLineTests"))
        kept.removePersistentDomain(forName: "OpenLineTests")
    }

    /// Whose connection never comes.
    private func line(_ cues: OrbCues = OrbCues(patience: .seconds(600))) -> OpenLine {
        OpenLine(
            request: {
                try await Task.sleep(for: .seconds(60))
                throw CancellationError()
            }, sound: { [sound] _ in sound }, kept: kept, cues: cues)
    }

    private func loud(_ peak: Int16) -> Data { withUnsafeBytes(of: peak.littleEndian) { Data($0) } }

    private func settle(_ isSo: () -> Bool) async {
        for _ in 0..<4000 where !isSo() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    /// The voice leaves out what can't be done there.
    @Test func saysWhatItIsOn() async {
        let line = line()
        await line.start(about: .init(threadID: "thr_a"))
        #expect(line.opening["type"] as? String == "start" && line.opening["device"] as? String == "watch")
        #expect((line.opening["view"] as? [String: Any])?["threadId"] as? String == "thr_a")
        #expect(OpenLine(on: .car).opening["device"] as? String == "car")
        line.hangUp()
    }

    @Test func putsTheirWordsTogether() async {
        let line = line()
        await line.start()
        line.receive(#"{"type":"ready"}"#)
        #expect(line.state == .open)
        line.receive(#"{"type":"transcript","role":"agent","itemId":"a","text":"Which ","final":false}"#)
        line.receive(#"{"type":"transcript","role":"agent","itemId":"a","text":"teal?","final":false}"#)
        #expect(line.line?.text == "Which teal?")
        line.receive(#"{"type":"transcript","role":"agent","itemId":"a","text":"Which teal?","final":true}"#)
        #expect(line.line?.text == "Which teal?")
        line.receive(#"{"type":"transcript","role":"user","itemId":"b","text":"The dark","final":false}"#)
        line.receive(#"{"type":"transcript","role":"user","itemId":"b","text":"The darker one","final":true}"#)
        #expect(line.line?.text == "The darker one")
        #expect(line.line?.role == .person)
        // What they say isn't gone for a word in between, and goes on where it was.
        line.receive(#"{"type":"transcript","role":"agent","itemId":"c","text":"Mm-hmm.","final":true}"#)
        line.receive(
            #"{"type":"transcript","role":"user","itemId":"b","text":"The darker one, please","final":true}"#)
        #expect(line.lines.map(\.text) == ["Which teal?", "The darker one, please", "Mm-hmm."])
        for id in ["d", "e", "f"] {
            line.receive(
                #"{"type":"transcript","role":"user","itemId":"\#(id)","text":"\#(id)","final":true}"#)
        }
        #expect(line.lines.map(\.text) == ["Mm-hmm.", "d", "e", "f"])
    }

    @Test func showsWhatItsAboutAndWhatWasAnswered() async throws {
        let line = line()
        var news = 0
        line.onAnswer = { news += 1 }
        await line.start(about: .init(threadID: "thr_a", entryID: "e1"))
        #expect(line.subject == .init(threadID: "thr_a", entryID: "e1"))
        line.receive(#"{"type":"ready"}"#)
        line.receive(#"{"type":"subject","subject":{"threadId":"thr_b","entryId":null}}"#)
        #expect(line.subject == .init(threadID: "thr_b"))
        line.receive(#"{"type":"answer","id":"x","entryId":"e1","label":"Teal","to":"Harbor","undoMs":5000}"#)
        let answer = try #require(line.answers.first)
        #expect(answer.text == "Teal, to Harbor")
        line.receive(#"{"type":"answer_undone","id":"x"}"#)
        #expect(line.answers.isEmpty)
        #expect(news == 2)
        // It can't be taken back for long.
        line.receive(#"{"type":"answer","id":"y","entryId":"e1","label":"Teal","undoMs":30}"#)
        #expect(line.answers.map(\.text) == ["Teal"])
        await settle { line.answers.isEmpty }
        #expect(line.answers.isEmpty)
        line.receive(#"{"type":"ui","id":"u","command":{"kind":"thread","threadId":"thr_c"}}"#)
        #expect(line.subject == .init(threadID: "thr_c"))
    }

    @Test func knowsWhenItsAtWork() async {
        let line = line()
        await line.start()
        line.receive(#"{"type":"ready"}"#)
        #expect(!line.isWorking)
        line.receive(#"{"type":"quiet","hangsUpInMs":15000}"#)
        line.receive(#"{"type":"working","isWorking":true}"#)
        #expect(line.isWorking && line.endsAt == nil)
        line.receive(#"{"type":"working","isWorking":false}"#)
        #expect(!line.isWorking)
        // What it did is lost along with the voice service.
        line.receive(#"{"type":"working","isWorking":true}"#)
        line.receive(#"{"type":"reconnecting"}"#)
        #expect(!line.isWorking)
        line.receive(#"{"type":"working","isWorking":true}"#)
        line.hangUp()
        #expect(!line.isWorking)
    }

    @Test func isToBeHeardWhileItConnectsAndOnceItListens() async {
        let line = line(OrbCues(patience: .zero, glance: .seconds(600)))
        await line.start()
        await settle { sound.log.last == "hum" }
        line.receive(#"{"type":"ready"}"#)
        #expect(sound.log == ["start", "hum", "ring"])
        line.receive(#"{"type":"reconnecting"}"#)
        await settle { sound.log.last == "hum" }
        // What bb says is on its way already.
        sound.remaining = 1
        line.receive(#"{"type":"ready"}"#)
        #expect(sound.log == ["start", "hum", "ring", "hum", "rest"])
        sound.remaining = 0
        line.receive(#"{"type":"reconnecting"}"#)
        await settle { sound.log.last == "hum" }
        line.hangUp()
        #expect(sound.log.suffix(2) == ["rest", "stop"])
    }

    @Test func knowsWhoIsToBeHeard() async {
        let line = line()
        await line.start()
        line.receive(#"{"type":"ready"}"#)
        sound.hear(loud(20_000))
        await settle { line.voice == .person }
        #expect(line.voice == .person)
        #expect(line.level > 0.5)
        (sound.remaining, sound.level) = (1, 0.3)
        sound.hear(loud(20_000))
        await settle { line.voice == .doubbleV }
        #expect(line.voice == .doubbleV)
        sound.remaining = 0
        line.setMuted(true)
        sound.hear(loud(20_000))
        await settle { line.voice == .nobody }
        #expect(line.voice == .nobody)
        #expect(line.level == 0)
        #expect(sound.log.last == "muted true")
    }

    @Test(arguments: [
        ("user", nil), ("idle", "Hung up after silence."),
        ("replaced", "The talk moved to another device."), ("error", "The key isn’t valid."),
    ] as [(String, String?)])
    func saysWhyItsOver(_ reason: String, _ words: String?) async {
        let line = line()
        await line.start()
        line.receive(#"{"type":"ready"}"#)
        line.receive(#"{"type":"ended","reason":"\#(reason)","message":"The key isn’t valid.","cost":0}"#)
        await settle { !line.isLive }
        #expect(!line.isLive)
        #expect(line.reason == words)
        #expect(sound.log.last == "stop")
    }

    @Test func goesOnWhenThePluginIsUpdated() async {
        let line = line()
        await line.start()
        line.receive(#"{"type":"ready"}"#)
        line.receive(#"{"type":"ended","reason":"reload","cost":0}"#)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(line.isLive)
        line.hangUp()
        #expect(line.reason == nil)
    }

    @Test func triesAnotherWayNextTime() {
        let began = Date(timeIntervalSince1970: 1_790_000_000)
        var held = LineLog(way: .sound, began: began)
        held.isConnected(true, at: began + 1)
        #expect(held.nextWay == .sound)
        for turn in 1...3 {
            held.isConnected(false, at: began + Double(turn * 40))
            held.isConnected(true, at: began + Double(turn * 40 + 2))
        }
        #expect(held.nextWay == .call)
        // It was turned away, or the person hung up first.
        #expect(LineLog(way: .sound, began: began).nextWay == .sound)
        #expect(LineLog(way: .call, began: began).nextWay == .sound)
    }
}
