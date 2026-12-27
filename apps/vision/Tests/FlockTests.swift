import Foundation
import SwiftUI
import Testing

@testable import BBVision

/// What the Mac's sender writes in its tests too; see `push/`.
private struct Samples: Decodable {
    struct Coordinator: Decodable {
        let id: String
        let hours: [Double?]
    }
    struct Sample: Decodable {
        let name: String
        let queue: Attention
        let working: Set<String>
        let state: FlockState
    }

    let now: Double
    let coordinators: [Coordinator]
    let samples: [Sample]

    var time: Date { Date(timeIntervalSince1970: now / 1000) }

    static let all: Samples = {
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../push/samples/states.json")
        return try! JSONDecoder().decode(Samples.self, from: Data(contentsOf: file))
    }()

    func state(of sample: Sample) -> FlockState {
        let lines = coordinators.map { (id: $0.id, hours: $0.hours) }
        return FlockState(
            sample.queue, paces: sample.queue.paces(lines, working: sample.working), at: time)
    }

    static func state(_ name: String) throws -> FlockState {
        try #require(all.samples.first { $0.name == name }).state
    }

    static func queue(_ name: String) throws -> Attention {
        try #require(all.samples.first { $0.name == name }).queue
    }
}

struct FlockStateTests {
    @Test func saysTheSameAsTheMacsSender() throws {
        #expect(Samples.all.samples.count > 10)
        for sample in Samples.all.samples {
            #expect(Samples.all.state(of: sample) == sample.state, "\(sample.name)")
        }
    }

    @Test func fitsIntoAPush() throws {
        for sample in Samples.all.samples {
            let size = try JSONEncoder().encode(sample.state).count
            #expect(size < 1600, "\(sample.name) takes \(size) bytes")
        }
        #expect(try Samples.state("many").lines.base64EncodedString().count < 1024)
        let crowd = (0..<400).map { Pace(id: "\($0)", hours: Array(repeating: 3, count: 14)) }
        let state = FlockState(try Samples.queue("many"), paces: crowd, at: .now)
        #expect(try JSONEncoder().encode(state).count < 3000)
    }

    @Test func keepsTheLinesCloseToWhatTheyWere() throws {
        let hours: [Double?] = [0.1, nil, 0.5, 3, 7.9, 24, 100, 4000, 0.01]
        let pace = FlockState.Line(Pace(id: "p", hours: hours, state: .waiting(.stuck))).pace
        #expect(pace.state == .waiting(.stuck) && pace.hours.count == 14)
        for (kept, known) in zip(pace.hours.suffix(hours.count), hours) {
            #expect((kept == nil) == (known == nil))
            guard let kept, let known else { continue }
            #expect(abs(kept / min(100, max(0.1, known)) - 1) < 0.02)
        }
    }

    @Test func offersWhatCanBeAnsweredFromTheLockScreen() throws {
        func title(_ name: String) throws -> String? {
            try Samples.state(name).card?.choice.map { $0.choice.short ?? $0.choice.title }
        }
        #expect(try title("question") == "Teal #12A594")
        #expect(try title("a long answer that fits") == "Keep them for a whole day")
        #expect(try title("ready") == "Run")
        #expect(try title("stuck") == "Ask Orchard")
        #expect(try title("plan") == "Start")
        #expect(try title("failed worker") == "Try again")
        #expect(try title("one small thing") == "Done")
        // What nobody could read on a button, or what takes the app.
        for name in ["long words", "several questions", "small things", "key", "command", "calm"] {
            #expect(try title(name) == nil, "\(name)")
        }
    }

    @Test func keepsTheAppsWords() throws {
        #expect(try Samples.state("question").card?.entry?.headline == "Harbor asks")
        #expect(try Samples.state("failed worker").card?.entry?.headline == "Fern’s worker failed")
        var newer = try Samples.state("question").card
        newer = try JSONDecoder().decode(
            FlockState.Thing.self,
            from: Data(
                #"{"id":"a","kind":"telepathy","thread":"t","project":"p","name":"N","since":1,"what":"W"}"#.utf8))
        #expect(newer?.entry == nil, "A newer sender's kind isn't shown, but doesn't break the rest")
    }

    @Test func sendsWhoeverGotAnAnswerToWork() throws {
        let before = try Samples.state("question")
        let next = before.updated(
            with: try Samples.queue("ready"), answered: before.asking, at: Samples.all.time)
        #expect(next.card?.name == "Lantern" && next.waiting == 2)
        let harbor = next.flock.first { Int($0.mark) == before.asking }
        #expect(harbor?.state == .working)
        #expect(next.flock.count == before.flock.count)
        let calm = before.updated(with: try Samples.queue("calm"), at: Samples.all.time)
        #expect(!calm.flock.contains { if case .waiting = $0.state { true } else { false } })
    }
}

#if os(iOS)
    @MainActor
    private final class Stage: FlockStage {
        var current: FlockScene?
        var steps: [String] = []
        var refuses = false

        init(_ state: FlockState? = nil, startedAt: Date = .now) {
            current = state.map { FlockScene(serverID: "s", startedAt: startedAt, state: $0) }
        }

        func begin(_ attributes: FlockAttributes, _ state: FlockState) async throws {
            steps.append("begin")
            if refuses { throw CancellationError() }
            current = FlockScene(
                serverID: attributes.serverID,
                startedAt: Date(timeIntervalSince1970: Double(attributes.startedAt)), state: state)
        }

        func show(_ state: FlockState) async {
            steps.append("show")
            current = current.map {
                FlockScene(serverID: $0.serverID, startedAt: $0.startedAt, state: state)
            }
        }

        func end() async {
            steps.append("end")
            current = nil
        }
    }

    @MainActor
    struct FlockKeeperTests {
        private let now = Date(timeIntervalSince1970: 1_800_000_000)

        private func wish(_ name: String, server: String = "s") throws -> FlockKeeper.Wish {
            .flock(server: server, try Samples.state(name))
        }

        @Test func beginsOnceSomethingIsGoingOn() async throws {
            let stage = Stage()
            let keeper = FlockKeeper(stage: stage)
            keeper.open()
            await keeper.follow(.unknown(server: "s"), at: now).value
            #expect(stage.steps.isEmpty)
            var quiet = try Samples.state("calm")
            quiet.working = 0
            await keeper.follow(.flock(server: "s", quiet), at: now).value
            #expect(stage.steps.isEmpty)
            await keeper.follow(try wish("question"), at: now).value
            #expect(stage.steps == ["begin"])
            #expect(stage.current?.state.asOf == 1_800_000_000)
        }

        @Test func showsOnlyWhatChanged() async throws {
            let stage = Stage()
            let keeper = FlockKeeper(stage: stage)
            await keeper.follow(try wish("question"), at: now).value
            await keeper.follow(try wish("question"), at: now + 60).value
            #expect(stage.steps == ["begin"])
            await keeper.follow(try wish("ready"), at: now + 70).value
            #expect(stage.steps == ["begin", "show"])
            // Or it would seem old.
            await keeper.follow(try wish("ready"), at: now + 70 + FlockKeeper.refresh).value
            #expect(stage.steps == ["begin", "show", "show"])
            #expect(FlockKeeper.refresh < FlockState.patience)
        }

        @Test func beginsAnewWheneverTheAppOpens() async throws {
            let stage = Stage(try Samples.state("question"), startedAt: now)
            let keeper = FlockKeeper(stage: stage)
            keeper.open()
            await keeper.follow(try wish("question"), at: now + 60).value
            #expect(stage.steps == ["show"], "It has only just come")
            await keeper.follow(try wish("question"), at: now + 7 * 3600).value
            #expect(stage.steps == ["show", "show"], "Only when the app opens")
            keeper.open()
            await keeper.follow(try wish("question"), at: now + 7 * 3600).value
            #expect(stage.steps.last == "begin")
            #expect(stage.current?.startedAt == now + 7 * 3600)
        }

        @Test func endsWhenSwitchedOffAndWithAnotherServer() async throws {
            let stage = Stage(try Samples.state("question"), startedAt: now)
            let keeper = FlockKeeper(stage: stage)
            await keeper.follow(.unknown(server: "s"), at: now).value
            #expect(stage.current != nil)
            await keeper.follow(.unknown(server: "other"), at: now).value
            #expect(stage.current == nil)
            await keeper.follow(try wish("question", server: "other"), at: now).value
            #expect(stage.current?.serverID == "other")
            await keeper.follow(.nothing, at: now).value
            #expect(stage.current == nil)
        }

        @Test func asksOnceIfItIsNotAllowed() async throws {
            let stage = Stage()
            stage.refuses = true
            let keeper = FlockKeeper(stage: stage)
            await keeper.follow(try wish("question"), at: now).value
            await keeper.follow(try wish("ready"), at: now).value
            #expect(stage.steps == ["begin"])
            stage.refuses = false
            keeper.open()
            await keeper.follow(try wish("ready"), at: now).value
            #expect(stage.steps == ["begin", "begin"] && stage.current != nil)
        }
    }

    @MainActor
    struct FlockDeskTests {
        @MainActor
        private final class Server {
            var asked: [String] = []
            var queue: Attention
            var isGone = false
            var accepts = true

            init(_ queue: Attention) { self.queue = queue }

            func ask(_ what: String) throws {
                asked.append(what)
                if isGone { throw URLError(.cannotConnectToHost) }
            }

            var link: FlockDesk.Server {
                .init(
                    answer: { answer in
                        try await MainActor.run {
                            try self.ask("\(answer.action.rawValue) \(answer.values)")
                            self.queue = try Samples.queue("ready")
                            return AttentionReceipt(ok: self.accepts, answerId: "h1")
                        }
                    },
                    takeBack: { id in
                        try await MainActor.run {
                            try self.ask("undo \(id)")
                            self.queue = try Samples.queue("question")
                            return AttentionReceipt(ok: true)
                        }
                    },
                    attention: {
                        try await MainActor.run {
                            try self.ask("queue")
                            return self.queue
                        }
                    })
            }
        }

        private let server: Server
        private let stage: Stage
        private let desk: FlockDesk
        private let answer: AttentionAnswer

        init() throws {
            let server = Server(try Samples.queue("question"))
            let state = try Samples.state("question")
            stage = Stage(state)
            self.server = server
            let link = server.link
            desk = FlockDesk(stage: stage, holdTime: .milliseconds(100)) { link }
            answer = try #require(state.card?.choice).answer
        }

        @Test func showsUndoAloneAndThenTheNextCard() async throws {
            await desk.give(answer, saying: "Teal sent")
            #expect(server.asked == [#"answer ["teal"]"#, "queue"])
            let held = try #require(stage.current?.state)
            #expect(held.undo?.text == "Teal sent" && held.undo?.answer == "h1")
            #expect(held.card?.name == "Lantern")
            // If the app is gone by then, iOS shows the next card all the same.
            #expect(abs(held.staleDate.timeIntervalSinceNow - 5) < 1.5)
            #expect(FlockNews(held, isStale: false).headline == "Teal sent")
            #expect(FlockNews(held, isStale: true).headline == "Lantern can start this")
            #expect(!FlockNews(held, isStale: true).isOld)
            await desk.letsGo?.value
            let next = try #require(stage.current?.state)
            #expect(next.undo == nil && next.card?.name == "Lantern")
            #expect(next.staleDate.timeIntervalSinceNow > 14 * 60)
            #expect(server.asked.count == 2, "Nothing more to ask")
        }

        @Test func takesTheAnswerBack() async throws {
            await desk.give(answer, saying: "Teal sent")
            await desk.takeBack("h1")
            #expect(server.asked.suffix(2) == ["undo h1", "queue"])
            #expect(stage.current?.state.undo == nil)
            #expect(stage.current?.state.card?.name == "Harbor")
            await desk.letsGo?.value
            #expect(stage.current?.state.card?.name == "Harbor")
        }

        @Test func answersOnceHoweverOftenItIsTapped() async throws {
            async let one: Void = desk.give(answer, saying: "Teal sent")
            async let other: Void = desk.give(answer, saying: "Teal sent")
            _ = await (one, other)
            await desk.give(answer, saying: "Teal sent")
            #expect(server.asked.count == 2)
            #expect(stage.current?.state.undo != nil)
        }

        @Test func saysWhenItDidNotGetThrough() async throws {
            server.isGone = true
            await desk.give(answer, saying: "Teal sent")
            let state = try #require(stage.current?.state)
            #expect(state.undo == nil && state.card?.name == "Harbor")
            #expect(FlockNews(state, isStale: false).what == "Not sent")
            server.isGone = false
            await desk.give(answer, saying: "Teal sent")
            #expect(stage.current?.state.isUnsent == nil && stage.current?.state.undo != nil)
        }

        @Test func goesOnIfSomeoneElseWasFaster() async throws {
            server.accepts = false
            await desk.give(answer, saying: "Teal sent")
            #expect(stage.current?.state.undo == nil)
            #expect(stage.current?.state.card?.name == "Lantern")
        }

        @Test func leavesAloneWhatTheAppShowedSince() async throws {
            await desk.give(answer, saying: "Teal sent")
            await stage.show(try Samples.state("stuck"))
            await desk.letsGo?.value
            #expect(stage.current?.state.card?.name == "Orchard")
        }
    }

    /// Draws all of it, for a person to look at in the folder `BB_PICTURES`.
    @MainActor
    struct FlockPictureTests {
        private struct Moment {
            let name: String
            let news: FlockNews
        }

        private func moments() throws -> [Moment] {
            var moments: [Moment] = []
            for sample in Samples.all.samples {
                var state = sample.state
                // The minutes count from now.
                if let card = state.card, card.kind == "stuck" {
                    state.card = .init(
                        id: card.id, kind: card.kind, thread: card.thread, project: card.project,
                        name: card.name, coordinator: card.coordinator,
                        since: Int(Date.now.timeIntervalSince1970) - 48 * 60, what: card.what)
                }
                moments.append(.init(name: sample.name, news: .init(state, isStale: false)))
                if ["calm", "question"].contains(sample.name) {
                    moments.append(.init(name: "\(sample.name), old", news: .init(state, isStale: true)))
                }
            }
            let question = try Samples.state("question")
            var answered = question.updated(
                with: try Samples.queue("ready"), answered: question.asking, at: Samples.all.time)
            answered.undo = .init(answer: "h", text: "Teal sent", until: 0, line: question.asking)
            moments.append(.init(name: "answered", news: .init(answered, isStale: false)))
            var unsent = question
            unsent.isUnsent = true
            moments.append(.init(name: "not sent", news: .init(unsent, isStale: false)))
            return moments
        }

        private func height(_ view: some View, width: Double, _ size: DynamicTypeSize) -> Double {
            UIHostingController(rootView: view.dynamicTypeSize(size))
                .sizeThatFits(in: CGSize(width: width, height: 1000)).height
        }

        @Test func isNeverHigherThanIOSAllows() throws {
            for moment in try moments() {
                for size in [DynamicTypeSize.large, .xxxLarge, .accessibility3] {
                    for width in [340.0, 371, 408] {
                        let height = height(LockedFlock(news: moment.news), width: width, size)
                        #expect(height <= 160, "\(moment.name), \(size), \(width) wide")
                        // What stands on the lines may not be higher than the place it gets.
                        let words = self.height(
                            VStack(spacing: 0) {
                                if moment.news.isOld { Text(moment.news.heard).font(.subheadline) }
                                if moment.news.hasCard { FlockWords(news: moment.news) }
                                FlockCounts(news: moment.news)
                            }.dynamicTypeSize(...DynamicTypeSize.xxLarge), width: width - 32, size)
                        #expect(words <= 135, "\(moment.name), \(size), \(width) wide")
                    }
                }
            }
        }

        @Test func fitsIntoTheIslandHeldOpen() throws {
            for moment in try moments() {
                for size in [DynamicTypeSize.large, .accessibility3] {
                    // Of the 160 points, the row beside the camera takes the rest.
                    #expect(height(IslandCard(news: moment.news), width: 340, size) <= 118, "\(moment.name)")
                }
            }
        }

        @Test func followsTheLineOfWhoeverAsks() throws {
            func lead(_ name: String) throws -> Pace? {
                FlockNews(try Samples.state(name), isStale: false).lead
            }
            let question = try Samples.state("question")
            #expect(try lead("question")?.id == question.asking.map { "\($0)" })
            #expect(try lead("stuck")?.state == .waiting(.stuck))
            // With nothing asked, or small things only, it's how all of them do.
            let middle = question.paces.level(0.5).hours
            #expect(try lead("calm")?.hours == middle && lead("one small thing")?.hours == middle)
            var new = question
            new.lines = Data(
                question.flock.flatMap { line in
                    Int(line.mark) == question.asking
                        ? FlockState.Line(mark: line.mark, state: line.state, days: Array(repeating: 0, count: 14)).bytes
                        : line.bytes
                })
            #expect(FlockNews(new, isStale: false).lead?.hours.contains { $0 != nil } == true)
            new.lines = Data()
            #expect(FlockNews(new, isStale: false).lead == nil)
        }

        @Test func isSetInSanFrancisco() throws {
            for moment in try moments() {
                let news = moment.news
                let fonts = PrintedFonts(
                    VStack {
                        LockedFlock(news: news).frame(width: 371)
                        SmallFlock(news: news).frame(width: 176, height: 72)
                        IslandCard(news: news).frame(width: 340)
                        HStack {
                            IslandSign(news: news)
                            IslandCount(news: news)
                            IslandMinimal(news: news)
                            IslandSymbol(news: news)
                            IslandWork(news: news)
                        }
                    })
                #expect(!fonts.names.isEmpty && fonts.others.isEmpty, "\(moment.name): \(fonts.others)")
            }
        }

        /// iOS asks for more sizes than it shows, and the widgets quit over a wrong one.
        @Test func takesWhateverRoomIOSAsksAbout() throws {
            struct Room: Layout {
                let proposal: ProposedViewSize

                func sizeThatFits(
                    proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
                ) -> CGSize { CGSize(width: 300, height: 160) }

                func placeSubviews(
                    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
                ) {
                    for view in subviews { view.place(at: bounds.origin, proposal: self.proposal) }
                }
            }
            let rooms: [ProposedViewSize] = [
                .zero, .unspecified, .infinity, .init(width: 12, height: 12),
                .init(width: nil, height: 160), .init(width: 371, height: nil),
            ]
            for moment in try moments() {
                for room in rooms {
                    let views = Room(proposal: room) {
                        LockedFlock(news: moment.news)
                        SmallFlock(news: moment.news)
                        IslandCard(news: moment.news)
                    }
                    #expect(ImageRenderer(content: views).uiImage != nil, "\(moment.name)")
                }
            }
        }

        @Test func drawsEveryMoment() throws {
            let folder = ProcessInfo.processInfo.environment["BB_PICTURES"].map { URL(filePath: $0) }
            for moment in try moments() {
                for scheme in [ColorScheme.light, .dark] {
                    let ground = LockedFlock.ground
                    let view = LockedFlock(news: moment.news)
                        .frame(width: 371)
                        .background(scheme == .dark ? ground.dark : ground.light)
                        .clipShape(.rect(cornerRadius: 26))
                        .padding(12)
                        .background(Color(hex: scheme == .dark ? 0x30284A : 0x7C6A96))
                    try draw(view, scheme, "lock \(moment.name) \(scheme)", folder)
                }
                let large = LockedFlock(news: moment.news).frame(width: 371)
                    .background(LockedFlock.ground.light).dynamicTypeSize(.xxxLarge)
                try draw(large, .light, "large \(moment.name)", folder)
                // On the smallest watch, one in between and the largest.
                let small = VStack(spacing: 8) {
                    ForEach([(152, 69.5), (176, 72.5), (194, 80.5)], id: \.0) { width, height in
                        SmallFlock(news: moment.news).frame(width: width, height: height)
                            .clipShape(.rect(cornerRadius: 20))
                    }
                }
                .padding(10).background(.black)
                try draw(small, .dark, "small \(moment.name)", folder)
                let island = VStack(spacing: 14) {
                    HStack {
                        IslandSign(news: moment.news).frame(width: 52, height: 37)
                        Color.black.frame(width: 125, height: 37)
                        IslandCount(news: moment.news).frame(width: 52, height: 37)
                        IslandMinimal(news: moment.news).frame(width: 37, height: 37)
                    }
                    HStack {
                        IslandSymbol(news: moment.news)
                        Spacer()
                        IslandWork(news: moment.news)
                    }
                    IslandCard(news: moment.news).frame(width: 340)
                }
                .frame(width: 355)
                .padding(12)
                .background(.black)
                try draw(island, .dark, "island \(moment.name)", folder)
            }
        }

        private func draw(
            _ view: some View, _ scheme: ColorScheme, _ name: String, _ folder: URL?
        ) throws {
            let renderer = ImageRenderer(content: view.environment(\.colorScheme, scheme))
            renderer.scale = 2
            let picture = try #require(renderer.uiImage?.pngData(), "\(name)")
            guard let folder else { return }
            try picture.write(
                to: folder.appending(path: name.replacing(" ", with: "-").replacing(",", with: "") + ".png"))
        }
    }
#endif
