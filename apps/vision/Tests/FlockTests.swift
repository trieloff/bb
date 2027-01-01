import Foundation
import SwiftUI
import Testing

@testable import BBVision

/// What the Mac's sender writes in its tests too; see `push/`.
private struct Samples: Decodable {
    struct Sample: Decodable {
        let name: String
        let queue: Attention
        let state: FlockState
    }

    let now: Double
    let work: Water.Work
    let water: Data
    let backlog: Int
    let samples: [Sample]

    var time: Date { Date(timeIntervalSince1970: now / 1000) }

    static let all: Samples = {
        let file = AppFiles.folder.appending(path: "push/samples/states.json")
        return try! JSONDecoder().decode(Samples.self, from: Data(contentsOf: file))
    }()

    var news: WaterNews? { WaterNews(Water(work), at: time) }

    /// As the sender writes it once it knows the week's work.
    static func state(_ name: String) throws -> FlockState {
        var state = try dry(name)
        (state.water, state.backlog) = (all.water, all.backlog)
        return state
    }

    /// Without, as before that, and from an older sender.
    static func dry(_ name: String) throws -> FlockState {
        try #require(all.samples.first { $0.name == name }).state
    }

    static func queue(_ name: String) throws -> Attention {
        try #require(all.samples.first { $0.name == name }).queue
    }
}

struct FlockStateTests {
    @Test func saysTheSameAsTheMacsSender() throws {
        #expect(Samples.all.samples.count > 10)
        let news = try #require(Samples.all.news)
        #expect(news.layers.bytes == Samples.all.water && news.backlog == Samples.all.backlog)
        for sample in Samples.all.samples {
            let state = FlockState(sample.queue, water: news, at: Samples.all.time)
            #expect(try state == Samples.state(sample.name), "\(sample.name)")
            let dry = FlockState(sample.queue, at: Samples.all.time)
            #expect(dry == sample.state, "\(sample.name)")
        }
    }

    @Test func fitsIntoAPush() throws {
        for sample in Samples.all.samples {
            let size = try JSONEncoder().encode(Samples.state(sample.name)).count
            #expect(size < 1600, "\(sample.name) takes \(size) bytes")
        }
    }

    /// Older senders and apps know lines, and this one's nothing they'd miss.
    @Test func readsWhatOlderAndNewerSendersSay() throws {
        let old = try JSONDecoder().decode(
            FlockState.self,
            from: Data(#"{"asOf":1800000000,"waiting":2,"working":3,"lines":"qYQBpreR"}"#.utf8))
        #expect(old.waiting == 2 && old.layers == nil && old.backlog == nil)
        let newer = try JSONDecoder().decode(
            FlockState.self,
            from: Data(#"{"asOf":1800000000,"waiting":0,"working":3,"water":"AAEC","tide":1}"#.utf8))
        #expect(newer.layers == nil, "What can't be water isn't drawn")
    }

    /// Water alone is no news, or there'd be a push every few minutes.
    @Test func isTheSameWithOtherWater() throws {
        let state = try Samples.state("question")
        var other = state
        other.water = Data(repeating: 9, count: 384)
        other.backlog = 27
        #expect(state.isSame(as: other) && other.isSame(as: state))
        #expect(try !state.isSame(as: Samples.dry("question")))
        other.waiting += 1
        #expect(!state.isSame(as: other))
    }

    @Test func offersWhatCanBeAnsweredFromTheWatch() throws {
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
        #if os(iOS) && !targetEnvironment(macCatalyst)
            let small = FlockNews(try Samples.state("small things"), isStale: false)
            #expect(small.headline == Word.forYou(small.state.card?.things ?? 0))
            #expect(small.what == small.entry?.text && small.next == "Next: \(small.headline)")
        #endif
        #expect(try Samples.state("failed worker").card?.entry?.headline == "Fern’s worker failed")
        var newer = try Samples.state("question").card
        newer = try JSONDecoder().decode(
            FlockState.Thing.self,
            from: Data(
                #"{"id":"a","kind":"telepathy","thread":"t","project":"p","name":"N","since":1,"what":"W"}"#.utf8))
        #expect(newer?.entry == nil, "A newer sender's kind isn't shown, but doesn't break the rest")
    }

    @Test func keepsTheWaterForTheNextCard() throws {
        var before = try Samples.state("question")
        before.isUnsent = true
        let next = before.updated(with: try Samples.queue("ready"), at: Samples.all.time)
        #expect(try next == Samples.state("ready"))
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
            #expect(FlockNews(held, isStale: true).headline == "Lantern can start")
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
                var state = try Samples.state(sample.name)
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
                    moments.append(
                        .init(name: "\(sample.name), dry", news: .init(sample.state, isStale: false)))
                }
            }
            let question = try Samples.state("question")
            var answered = question.updated(
                with: try Samples.queue("ready"), at: Samples.all.time)
            answered.undo = .init(answer: "h", text: "Teal sent", until: 0)
            moments.append(.init(name: "answered", news: .init(answered, isStale: false)))
            var unsent = question
            unsent.isUnsent = true
            moments.append(.init(name: "not sent", news: .init(unsent, isStale: false)))
            var last = answered
            (last.card, last.waiting) = (nil, 0)
            moments.append(.init(name: "last answered", news: .init(last, isStale: false)))
            // As much as there can be of everything.
            for (sample, waiting) in [("stuck", 28), ("long words", 128), ("calm", 0)] {
                var crowd = try Samples.state(sample)
                (crowd.waiting, crowd.working, crowd.failing) = (waiting, 104, 115)
                (crowd.open, crowd.draft, crowd.issues) = (230, 126, 1840)
                moments.append(.init(name: "crowd \(waiting)", news: .init(crowd, isStale: false)))
            }
            return moments
        }

        private func size(_ view: some View, width: Double, _ size: DynamicTypeSize) -> CGSize {
            UIHostingController(rootView: view.dynamicTypeSize(size))
                .sizeThatFits(in: CGSize(width: width, height: 1000))
        }

        /// How much it takes more than it gets is only from rounding to pixels.
        private static let pixel = 0.5

        /// Nor wider, which a number or a count that doesn't shrink would make it.
        @Test func isNeverLargerThanIOSAllows() async throws {
            for moment in try moments() {
                await Task.yield()
                for size in [DynamicTypeSize.large, .xxxLarge, .accessibility3] {
                    for width in [340.0, 371, 408] {
                        for isFullscreen in [false, true] {
                            let room = self.size(
                                LockedFlock(news: moment.news, isFullscreen: isFullscreen), width: width, size)
                            #expect(
                                (84...160).contains(room.height) && room.width <= width + Self.pixel,
                                "\(moment.name), \(size), \(width) wide, in StandBy \(isFullscreen): \(room)")
                        }
                    }
                }
            }
        }

        /// An iPad has none, and other pixels to round to.
        @Test(.enabled(if: UIDevice.current.userInterfaceIdiom == .phone))
        func fitsIntoTheIslandHeldOpen() async throws {
            for moment in try moments() {
                await Task.yield()
                for size in [DynamicTypeSize.large, .accessibility3] {
                    // Of the 160 points, the row beside the camera takes the rest. The card goes
                    // to the lower edge.
                    let room = self.size(IslandCard(news: moment.news), width: 371, size)
                    #expect(room.height <= 122 && room.width <= 371 + Self.pixel, "\(moment.name): \(room)")
                }
            }
        }

        @Test func isSetInSanFrancisco() async throws {
            for moment in try moments() {
                await Task.yield()
                let news = moment.news
                let fonts = PrintedFonts(
                    VStack {
                        LockedFlock(news: news).frame(width: 371)
                        SmallFlock(news: news).frame(width: 176, height: 72)
                        IslandCard(news: news).frame(width: 371)
                        HStack {
                            IslandSign(news: news)
                            IslandCount(news: news)
                            IslandMinimal(news: news)
                            IslandNumber(news: news)
                            IslandAsker(news: news)
                        }
                    })
                #expect(!fonts.names.isEmpty && fonts.others.isEmpty, "\(moment.name): \(fonts.others)")
            }
        }

        /// iOS asks for more sizes than it shows, and the widgets quit over a wrong one.
        @Test func takesWhateverRoomIOSAsksAbout() async throws {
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
                await Task.yield()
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

        @Test func drawsEveryMoment() async throws {
            let folder = ProcessInfo.processInfo.environment["BB_PICTURES"].map { URL(filePath: $0) }
            for moment in try moments() {
                await Task.yield()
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
                // In StandBy, and with the screen always on.
                let night = VStack(spacing: 20) {
                    LockedFlock(news: moment.news, isFullscreen: true)
                    LockedFlock(news: moment.news).environment(\.isLuminanceReduced, true)
                }
                .frame(width: 371).background(.black)
                try draw(night, .dark, "night \(moment.name)", folder)
                let large = LockedFlock(news: moment.news).frame(width: 340)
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
                        IslandNumber(news: moment.news)
                        Spacer()
                        IslandAsker(news: moment.news)
                    }
                    .padding(.horizontal, IslandCard.margin)
                    IslandCard(news: moment.news).frame(width: 371)
                }
                .frame(width: 371)
                .background(.black)
                .clipShape(.rect(cornerRadius: 40))
                .padding(12)
                .background(.gray)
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
