import Metal
import Testing
import UIKit

@testable import BBVision

/// What the sign on the button to talk shows of a thread, and when it has to be drawn.
@MainActor
struct ThreadSignTests {
    private typealias News = SignCourse.News
    private typealias Told = SignPlay.Told

    private let thinks = News(isWorking: true)

    private func calling(_ running: Set<String>, last: String? = nil) -> News {
        News(isWorking: true, running: running, lastCall: last ?? running.max())
    }

    /// Each state it shows from then on without hearing anything, and when that begins.
    private func shown(_ course: inout SignCourse, from start: Double, to end: Double) -> [(SignCourse.Doing, Double)] {
        var all = [(course.doing, start)]
        for step in 1...Int(((end - start) * 100).rounded()) {
            course.step(to: start + Double(step) / 100)
            if course.doing != all.last?.0 { all.append((course.doing, start + Double(step) / 100)) }
        }
        return all
    }

    @Test func showsACallThatWasOverAtOnce() {
        var course = SignCourse(thinks, at: 0)
        // It ran and ended between two updates.
        course.hear(calling([], last: "read"), at: 5)
        #expect(course.doing == .calling && course.calls == 1)
        let all = shown(&course, from: 5, to: 8)
        #expect(all.map(\.0) == [.calling, .thinking])
        #expect(abs(all[1].1 - 5.6) < 0.02)
    }

    @Test func takesNoOldCallForANewOne() {
        var course = SignCourse(calling([], last: "read"), at: 0)
        course.hear(calling(["build"]), at: 1)
        course.hear(calling([], last: "build"), at: 2)
        course.step(to: 4)
        // The row with the last one is gone, or folded.
        course.hear(calling([], last: "read"), at: 5)
        course.hear(calling([], last: "build"), at: 6)
        #expect(course.doing == .thinking && course.begun == 1)
    }

    @Test func neverFlickers() {
        var course = SignCourse(thinks, at: 0)
        var changes: [Double] = [], doing = course.doing
        for step in 1...600 {
            let time = Double(step) / 60
            // A call begins every 0.2 s and runs for half of that.
            let call = Int(time * 5)
            course.hear(calling(time * 5 - Double(call) < 0.5 ? ["\(call)"] : [], last: "\(call)"), at: time)
            if course.doing != doing { (doing, changes) = (course.doing, changes + [time]) }
        }
        #expect(changes.count == 1, "\(changes)")
        // Thinking and writing in turns, each too short to be seen.
        for step in 1...600 {
            let time = 20 + Double(step) / 60, isWriting = Int(time * 4) % 2 == 0
            course.hear(isWriting ? News(isWorking: true, answer: "a", written: step) : thinks, at: time)
            if course.doing != doing { (doing, changes) = (course.doing, changes + [time]) }
        }
        #expect(zip(changes, changes.dropFirst()).allSatisfy { $1 - $0 >= SignCourse.least - 0.001 })
    }

    @Test func countsTheCallsThatRun() {
        var course = SignCourse(calling(["a", "b", "c", "d", "e"]), at: 0)
        #expect(course.calls == 4 && course.running == 5)
        for (left, time) in [(["a", "b", "c"], 1.0), (["a", "b"], 2), (["b"], 3)] {
            course.hear(calling(Set(left), last: "e"), at: time)
            #expect(course.calls == left.count && course.doing == .calling)
        }
        course.hear(calling([], last: "e"), at: 4)
        #expect(course.doing == .calling && course.calls == 0, "It waits a moment for the next")
        course.step(to: 4.45)
        #expect(course.doing == .calling)
        course.step(to: 4.55)
        #expect(course.doing == .thinking)
    }

    @Test func putsTheAgentsWorkBeforeTyping() {
        var course = SignCourse(at: 0)
        course.press(at: 1)
        #expect(course.doing == .typing)
        course.hear(thinks, at: 2)
        #expect(course.doing == .thinking)
        course.press(at: 5)
        #expect(course.doing == .thinking)
        course.hear(News(), at: 5.5)
        #expect(course.doing == .typing, "The last key was only just pressed")
        course.step(to: 6.3)
        #expect(course.doing == .rest)
    }

    @Test(arguments: [News(isWorking: true), News(isWorking: true, running: ["a"]), News(isWorking: true, answer: "a")])
    func restsOnceItsStoppedOrFails(_ news: SignCourse.News) {
        var play = SignPlay(Told(threadID: "1", news: news), at: 0)
        play.hear(Told(threadID: "1"), at: 0.2)
        #expect(play.course.doing != .rest, "A state stays for a moment")
        #expect(play.next.map { abs($0 - 0.6) < 0.001 } == true, "Nobody would look again")
        #expect(run(&play, from: 0.2, for: 2).last == 0)
        #expect(play.isHome && play.next == nil)
    }

    @Test func writesASwellForAFewWords() {
        var course = SignCourse(thinks, at: 0)
        for step in 1...40 { course.hear(News(isWorking: true, answer: "a", written: step * 5), at: 1 + Double(step) / 20) }
        #expect(course.doing == .writing && (5...7).contains(course.swells), "\(course.swells)")
        let all = shown(&course, from: 3, to: 5)
        #expect(all.map(\.0) == [.writing, .thinking] && abs(all[1].1 - 3.9) < 0.02)
    }

    // MARK: - Its drops

    /// How many pictures a second it asks for, 30 times a second.
    @discardableResult
    private func run(_ play: inout SignPlay, from start: Double, for time: Double) -> [Float] {
        (1...Int(time * 30)).map { step in
            play.step(to: start + Double(step) / 30)
            return play.rate
        }
    }

    @Test func drawsOnlyWhatMoves() {
        var play = SignPlay(Told(threadID: "1"), at: 0)
        #expect(play.rate == 0 && play.isHome)
        play.hear(Told(threadID: "1", news: thinks), at: 1)
        play.wake(at: 1)
        #expect(play.rate == 15)
        #expect(run(&play, from: 1, for: 60).suffix(60).allSatisfy { $0 == 15 })
        play.hear(Told(threadID: "1", news: calling(["build"])), at: 70)
        play.wake(at: 70)
        let rates = run(&play, from: 70, for: 5)
        #expect(rates.first == 30 && rates.suffix(100).allSatisfy { $0 == 0 }, "A call that just runs is drawn")
        #expect(play.next == nil && !play.isHome)
    }

    @Test func answersEachKeyAndThenStandsStill() {
        var play = SignPlay(Told(threadID: "1", keys: 7), at: 0)
        #expect(play.isHome, "Those were pressed before")
        play.hear(Told(threadID: "1", keys: 8), at: 1)
        run(&play, from: 1, for: 0.9)
        #expect(play.rate == 0 && play.course.doing == .typing)
        play.hear(Told(threadID: "1", keys: 9), at: 2)
        #expect(play.rate == 30)
    }

    @Test func isAnotherThreadAtOnce() {
        var play = SignPlay(Told(threadID: "1", news: calling(["a", "b"])), at: 0)
        play.hear(Told(threadID: "2", news: News(isWorking: true, answer: "x", written: 900)), at: 0.1)
        #expect(play.course.doing == .writing && play.rate == 0, "It glides over from the other")
        play.hear(Told(threadID: "3"), at: 0.2)
        #expect(play.isHome)
        play.hear(Told(), at: 0.3)
        #expect(play.isHome)
    }

    @Test func isTheIconForATalkAndGoesOnAfterwards() {
        let news = calling(["a", "b", "c"])
        var play = SignPlay(Told(threadID: "1", news: news), at: 0)
        play.hear(Told(threadID: "1", news: news, isTaken: true), at: 1)
        play.wake(at: 1)
        let before = play.drops.pose(side: 108, points: 36)
        #expect(!play.isHome, "It jumps")
        run(&play, from: 1, for: SignPlay.wayHome)
        let icon = SignDrops(at: SignCourse(at: 0)).pose(side: 108, points: 36)
        for (drop, home) in zip(play.drops.pose(side: 108, points: 36).drops, icon.drops) {
            #expect(abs(drop.y - home.y) < 0.04 && abs(drop.z - home.z) < 0.04, "The talk begins before it's there")
        }
        run(&play, from: 1 + SignPlay.wayHome, for: 0.4)
        #expect(play.isHome && play.drops.pose(side: 108, points: 36) != before)
        play.hear(Told(threadID: "1", news: news), at: 9)
        #expect(play.course.doing == .calling && play.rate == 30, "It has to glide there from the icon")
    }

    // MARK: - What the conversation says

    private func run(_ id: String, _ calls: [(String, String)]) -> String {
        let calls = calls.map { id, state in
            """
            {"id":"\(id)","title":"ls","isCommand":true,"glyph":"terminal","state":"\(state)","startedAt":1,"added":0,
             "removed":0,"hasContent":false,"ports":[],"version":"1"}
            """
        }
        return """
            {"kind":"run","id":"\(id)","startedAt":1,"isLive":true,"calls":[\(calls.joined(separator: ","))],"pictures":[]}
            """
    }

    private func answer(_ id: String, _ text: String) -> String {
        """
        {"kind":"answer","id":"\(id)","startedAt":1,"text":"\(text)","attachments":{"images":[],"files":[]},
         "isLive":true,"messageSeq":1,"seqEnd":1}
        """
    }

    @Test func readsWhatTheAgentDoesFromTheConversation() throws {
        let model = AppModel(
            defaults: UserDefaults(suiteName: "ThreadSignTests")!, credentials: CredentialStore(service: "ThreadSignTests"))
        let profile = ServerProfile(id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)
        let conversation = Conversation(threadID: "thr_a", projectID: nil, session: model.session(for: profile))
        func news(isWorking: Bool, _ order: [String], _ rows: String...) throws -> SignCourse.News {
            let working = isWorking ? #"{"label":"Working…","details":null,"startedAt":null}"# : "null"
            let ids = String(decoding: try JSONEncoder().encode(order), as: UTF8.self)
            let json = """
                {"order":\(ids),"rows":[\(rows.joined(separator: ","))],"working":\(working),"hasOlder":false,"requests":[]}
                """
            conversation.show(try JSONDecoder().decode(TimelineEngine.Update.self, from: Data(json.utf8)))
            return conversation.signNews
        }
        let idle = try news(isWorking: false, ["1"], run("1", [("a", "done")]))
        var course = SignCourse(idle, at: 0)
        course.hear(try news(isWorking: true, ["1"]), at: 1)
        #expect(course.doing == .thinking, "The last turn's call seems to be a new one")
        course.hear(try news(isWorking: true, ["1", "2"], run("2", [("b", "running"), ("c", "running")])), at: 2)
        #expect(course.doing == .calling && course.calls == 2)
        let written = try news(isWorking: true, ["1", "2", "3"], run("2", [("b", "done"), ("c", "done")]), answer("3", "Done"))
        #expect(written == News(isWorking: true, lastCall: "c", answer: "3", written: 4))
        // It waits for the person, or was stopped with a call under way.
        #expect(try news(isWorking: false, ["1", "2"], run("2", [("b", "running")])).running.isEmpty)
    }

    /// The icon's picture takes over from the drawing, and may not jump.
    @Test func restsAsTheIconsPicture() async throws {
        try compare(#require(await SignPainter.shared.value))
    }

    private func compare(_ painter: SignPainter) throws {
        let picture = try #require(UIImage(named: "TalkSign", in: nil, compatibleWith: .init(displayScale: 2))?.cgImage)
        let side = picture.width
        let look = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: SignPainter.format, width: side, height: side, mipmapped: false)
        look.usage = .renderTarget
        look.storageMode = .shared
        let texture = try #require(painter.device.makeTexture(descriptor: look))
        let pose = SignDrops(at: SignCourse(at: 0)).pose(side: Double(side), points: SignDrops.pictureSide)
        let buffer = try #require(painter.paint(pose, on: texture))
        buffer.commit()
        buffer.waitUntilCompleted()
        var drawn = [UInt8](repeating: 0, count: side * side * 4), known = drawn
        texture.getBytes(
            &drawn, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        CGContext(
            data: &known, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?
            .draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        let away = zip(drawn, known).map { abs(Int($0) - Int($1)) }
        #expect(known.contains { $0 > 0 })
        #expect(Double(away.reduce(0, +)) / Double(away.count) < 3)
    }
}
