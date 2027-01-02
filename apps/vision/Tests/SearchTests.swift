import Foundation
import Testing

@testable import BBVision

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let day: TimeInterval = 24 * 60 * 60

private func thread(
    _ id: String, title: String? = nil, _ state: ThreadSummary.State = .idle,
    under parent: String? = nil, in project: String = "a", daysAgo: Double = 0,
    settledDaysAgo: Double? = nil
) -> ThreadSummary {
    let date = now - daysAgo * day
    return ThreadSummary(
        id: id, projectID: project, projectName: project.uppercased(), title: title ?? id,
        state: state, isUnread: state == .unread, isPinned: false, updatedAt: date,
        parentID: parent, environmentIDs: ["env_\(id)"], createdAt: date, attentionAt: date,
        archivedAt: settledDaysAgo.map { now - $0 * day })
}

private func topic(
    _ name: String, _ threads: [String], in projects: [String] = ["a"], days: [Int] = [0, 1]
) -> Topic {
    Topic(id: name, name: name, threadIds: threads, projectIds: projects, days: days)
}

struct MarkedTextTests {
    private func marks(_ text: MarkedText) -> [String] { text.marks.map { String(text.text[$0]) } }

    @Test func marksAsJavaScriptCounts() {
        #expect(marks(MarkedText("👩🏽‍🎨 dark", ranges: [8..<12])) == ["dark"])
        #expect(marks(MarkedText("dark", ranges: [2..<9, 3..<3])) == [])
        #expect(marks(MarkedText("src/dark", positions: [0, 1, 2, 5])) == ["src", "a"])
    }

    @Test func marksEveryWordInAnyCase() {
        #expect(marks(MarkedText("Dark café in the dark", words: ["dark", "CAFE"])) == ["Dark", "café", "dark"])
    }

    @Test func beginsBeforeTheFirstMark() {
        let long = MarkedText(String(repeating: "word ", count: 20) + "then dark at last", words: ["dark"])
        let short = long.beginning(before: 12)
        #expect(short.text == "…word then dark at last" && marks(short) == ["dark"])
        let near = MarkedText("so dark", words: ["dark"])
        #expect(near.beginning(before: 12) == near)
    }
}

struct SearchTokenTests {
    @Test func leavesTheThreadsOfACoordinatorAndBelow() {
        let threads = [
            thread("lead"), thread("worker", under: "lead"), thread("helper", under: "worker"),
            thread("other"),
        ]
        let sieve = ThreadSieve([.coordinator(id: "lead", name: "Lead")], among: threads, at: now)
        #expect(threads.filter(sieve.leaves).map(\.id) == ["lead", "worker", "helper"])
    }

    @Test func offersWhatIsTypedOrWhereMostIs() {
        let projects = ["shop", "mail"].map { ProjectSummary(id: $0, name: $0, threads: []) }
        let lead = thread("lead", title: "Harbor")
        let found = [
            thread("1", under: "lead", in: "mail"), thread("2", .unread, in: "mail", daysAgo: 60),
            thread("3", in: "shop", daysAgo: 60),
        ]
        func offers(_ text: String, besides tokens: [SearchToken] = []) -> [String] {
            SearchToken.offers(
                for: text, besides: tokens, found: found, projects: projects, coordinators: [lead],
                at: now
            ).map(\.title)
        }
        #expect(offers("dark") == ["In mail", "From Harbor", "This week", "Unread"])
        #expect(offers("sho", besides: [.week]) == ["In shop", "From Harbor", "Unread"])
    }

    @Test func leavesTheThreadsOfATopic() {
        let threads = [thread("1"), thread("2", settledDaysAgo: 90), thread("3")]
        let sieve = ThreadSieve([SearchToken(topic("Kites", ["2", "3", "gone"]))], among: threads, at: now)
        #expect(threads.filter(sieve.leaves).map(\.id) == ["2", "3"])
    }
}

struct TopicTests {
    @Test func saysHowMuchThereIs() {
        let one = topic("Kites", ["1", "2"], in: ["a"], days: [3, 1, 0, 2, 2, 1])
        #expect(one.size(["a": "Shop"]) == "2 threads, Shop" && one.size([:]) == "2 threads")
        #expect(one.spokenSize([:]) == "2 threads, 1 project")
        let two = topic("Kites", ["1"], in: ["a", "b"])
        #expect(two.size(["a": "Shop"]) == "1 thread" && two.spokenSize([:]) == "1 thread, 2 projects")
        #expect(one.trend == "more than last week")
        #expect(topic("Kites", [], days: [4, 1]).trend == "less than last week")
        #expect(topic("Kites", [], days: [0, 0]).trend == "as much as last week")
    }

    @Test func itsLineGoesFromNothingToItsBusiestDay() {
        let heights = Pace(topic("Kites", [], days: [0, 2, 4])).hours.compactMap { $0.map(Pace.height) }
        let expected = [Pace.height(of: 0.1), 0.5, Pace.height(of: 100)]
        #expect(zip(heights, expected).allSatisfy { abs($0 - $1) < 0.001 } && heights.count == 3)
        #expect(Pace(topic("Kites", [], days: [0, 0])).hours == [0.1, 0.1])
    }
}

struct ThreadDaysTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func outline(
        _ open: [ThreadSummary], _ archived: [ThreadSummary] = [], horizon: Date? = nil,
        _ decisions: Decisions = Decisions(), scope: AppPlaces.Scope = .all,
        tokens: [SearchToken] = []
    ) -> [String] {
        func name(_ family: ThreadFamily) -> String {
            family.members.isEmpty
                ? family.id : "\(family.id)[\(family.members.map(name).joined(separator: " "))]"
        }
        return ThreadDays(
            open: open, archived: archived, horizon: horizon, decisions: decisions, scope: scope,
            sieve: ThreadSieve(tokens, among: open + archived, at: now), at: now, calendar: calendar
        ).days.map { "\($0.title): \($0.families.map(name).joined(separator: " "))" }
    }

    @Test func listsEverythingByDayTheLatestFirst() {
        let open = [
            thread("old", daysAgo: 1), thread("new"), thread("works", .running, daysAgo: 9),
            thread("child", under: "new", daysAgo: 1),
        ]
        let archived = [thread("settled", daysAgo: 5, settledDaysAgo: 0.1)]
        #expect(outline(open, archived) == ["Today: new[child] works settled", "Yesterday: old"])
    }

    @Test func holdsBackWhatOlderPagesMayComeBefore() {
        let open = [thread("new"), thread("old", daysAgo: 30)]
        let archived = [thread("s1", settledDaysAgo: 1), thread("s2", settledDaysAgo: 2)]
        let start = outline(open, archived, horizon: now - 2 * day)
        #expect(start.map { $0.split(separator: ": ")[1] } == ["new", "s1", "s2"])
        let next = outline(open, archived + [thread("s3", settledDaysAgo: 40)])
        #expect(Array(next.prefix(3)) == start && next.count == 5)
    }

    @Test func countsTheThreadsOfEachDayOnceTheyAreAllThere() {
        let open = [thread("new"), thread("child", under: "new"), thread("old", daysAgo: 1)]
        let archived = [thread("s1", settledDaysAgo: 1), thread("s2", settledDaysAgo: 2)]
        func counts(horizon: Date?, isGrowing: Bool) -> [Int?] {
            let days = ThreadDays(
                open: open, archived: archived, horizon: horizon, decisions: Decisions(),
                scope: .all, sieve: ThreadSieve([], among: open + archived, at: now), at: now,
                calendar: calendar)
            return days.days.map { days.count(of: $0, isGrowing: isGrowing) }
        }
        #expect(counts(horizon: nil, isGrowing: false) == [2, 2, 1])
        #expect(counts(horizon: now - 2 * day, isGrowing: true) == [2, 2, nil])
        #expect(counts(horizon: nil, isGrowing: true) == [nil, nil, nil], "No page is there yet")
    }

    @Test func aFamilyIsSettledTogetherOrListedApart() {
        let together = [
            thread("p", settledDaysAgo: 1), thread("c", under: "p", settledDaysAgo: 1),
        ]
        #expect(outline([], together) == ["Yesterday: p[c]"])
        let apart = [
            thread("c", under: "p", settledDaysAgo: 1), thread("p", settledDaysAgo: 1.2),
        ]
        #expect(outline([], apart) == ["Yesterday: c p"])
    }

    /// Its parent's row went from one thread to two while someone read, and so did today.
    @Test func whatIsShownStaysAsOlderPagesCome() {
        func days(_ archived: [ThreadSummary], horizon: Date?) -> [ThreadDays.Day] {
            ThreadDays(
                open: [], archived: archived, horizon: horizon, decisions: Decisions(), scope: .all,
                sieve: ThreadSieve([], among: archived, at: now), at: now, calendar: calendar
            ).days
        }
        let first = [thread("p", settledDaysAgo: 0), thread("s", settledDaysAgo: 2)]
        let start = days(first, horizon: now - 2 * day)
        let all = days(first + [thread("c", under: "p", settledDaysAgo: 7)], horizon: nil)
        #expect(all.map(\.count) == [1, 1, 1] && Array(all.prefix(2)) == start)
    }

    @Test func listsSnoozedOnesByTheDayTheyWake() {
        var decisions = Decisions()
        for (id, days) in [("b", 2.0), ("a", 1.0)] {
            decisions.snoozes[id] = .init(until: now + days * day, since: now)
        }
        let open = [thread("b", daysAgo: 1), thread("a", daysAgo: 3), thread("awake")]
        let days = outline(open, decisions, scope: .snoozed)
        #expect(days.first == "Tomorrow: a" && days.count == 2)
        #expect(outline(open, decisions, scope: .open) == ["Today: awake"])
    }

    private func outline(
        _ open: [ThreadSummary], _ decisions: Decisions, scope: AppPlaces.Scope
    ) -> [String] { outline(open, [], decisions, scope: scope) }
}

/// Answers as a server would, and notes what it's asked.
private final class Server: @unchecked Sendable {
    private let lock = NSLock()
    private var heard: [String] = []
    private var answers: [String: Result<String, any Error>]

    init(_ answers: [String: Result<String, any Error>]) { self.answers = answers }

    var paths: [String] { lock.withLock { heard } }

    func set(_ path: String, _ answer: Result<String, any Error>) {
        lock.withLock { answers[path] = answer }
    }

    var send: Searcher.Send {
        { request in
            try await Task.sleep(for: .milliseconds(1))
            let answer = self.lock.withLock {
                self.heard.append(
                    request.path + request.query.map { " \($0.name)=\($0.value ?? "")" }.joined())
                return self.answers[request.path]
            }
            return Data(try (answer ?? .failure(ThreadBoard.RequestFailure(status: 404))).get().utf8)
        }
    }
}

@MainActor
struct SearcherTests {
    private static func row(
        _ id: String, _ title: String, archivedAt: String = "null", at time: Int = 1_800_000_000_000
    ) -> String {
        """
        {"id":"\(id)","projectId":"a","title":"\(title)","runtime":{"displayStatus":"idle"},
         "latestAttentionAt":\(time),"lastReadAt":1800000000000,"updatedAt":0,"archivedAt":\(archivedAt)}
        """
    }

    private static let threads = """
        {"active":{"total":2,"totalCapped":false,"results":[
          {"thread":\(row("t1", "Dark mode")),"matches":[
            {"sourceKind":"title","text":"Dark mode","highlightRanges":[{"start":0,"end":4}],"sourceSeq":null},
            {"sourceKind":"assistant_message","text":"The dark theme","highlightRanges":[{"start":4,"end":8}],"sourceSeq":40}]}]},
         "archived":{"total":1,"totalCapped":false,"results":[
          {"thread":\(row("t2", "Mail", archivedAt: "1790000000000")),"matches":[
            {"sourceKind":"user_message","text":"dark logos","highlightRanges":[{"start":0,"end":4}],"sourceSeq":3}]}]}}
        """
    private static let work = """
        {"ok":true,"result":{"capped":false,"failure":"GitHub took too long.","results":[
          {"kind":"pull","repo":"e/shop","number":7,"title":"Dark cart","state":"open","checks":null,
           "url":"https://github.com/e/shop/pull/7","updatedAt":null,"threadId":"t1"}]}}
        """
    private static let paths = """
        {"paths":[{"kind":"file","path":"src/dark.css","name":"dark.css","score":5,"positions":[4,5,6,7]}],
         "truncated":false}
        """
    private static let workPath = "\(DecisionsAnswer.plugin)/searchWork"

    private let server = Server([
        "threads/search": .success(threads), workPath: .success(work),
        "projects/a/paths": .success(paths),
    ])
    private let searcher = Searcher()
    private let known = Searcher.Known(
        threads: [thread("t1", title: "Dark mode"), thread("far", in: "b")], names: ["a": "Shop"],
        decisions: Decisions(), time: now)

    init() { searcher.pause = .zero }

    private func find(_ query: Searcher.Query) async {
        await searcher.search(for: query, known: known, send: server.send)
    }

    private func ids(_ kind: FindingKind) -> [Finding.ID]? { searcher.parts[kind]?.found?.items.map(\.id) }

    @Test func findsThingsOfEachKind() async {
        await find(.init(" dark "))
        #expect(ids(.threads) == [.thread("t1")])
        #expect(ids(.messages) == [.message("t1", 40), .message("t2", 3)])
        #expect(searcher.parts[.threads]?.found?.count == "1+")
        #expect(searcher.parts[.work]?.found?.remark == "GitHub took too long.")
        #expect(ids(.files) == [.file(threadID: "t1", path: "src/dark.css")])
        // A workspace that can't be read doesn't take the others along.
        #expect(searcher.parts[.files]?.found?.places == ["A"])
        #expect(server.paths.contains { $0.contains("projects/b/paths") })
        #expect(server.paths.contains { $0.hasSuffix("environmentId=env_t1") })
    }

    @Test func archivedThreadsStandAmongTheOthers() async {
        func result(_ id: String, _ time: Int, isArchived: Bool = false, saidAt seq: Int) -> String {
            """
            {"thread":\(Self.row(id, id, archivedAt: isArchived ? "1" : "null", at: time)),"matches":[
              {"sourceKind":"title","text":"\(id)","highlightRanges":[],"sourceSeq":null},
              {"sourceKind":"user_message","text":"dark","highlightRanges":[],"sourceSeq":\(seq)}]}
            """
        }
        server.set(
            "threads/search",
            .success(
                """
                {"active":{"total":2,"totalCapped":false,"results":[
                  \(result("new", 4, saidAt: 900)),\(result("old", 2, saidAt: 70))]},
                 "archived":{"total":2,"totalCapped":false,"results":[
                  \(result("done", 3, isArchived: true, saidAt: 8)),
                  \(result("about", 1, isArchived: true, saidAt: 1))]}}
                """))
        await find(.init("dark"))
        #expect(ids(.threads) == ["new", "done", "old", "about"].map(Finding.ID.thread))
        // A title with all the words comes before later ones with some.
        await find(.init("bo ab"))
        #expect(ids(.threads) == ["about", "new", "done", "old"].map(Finding.ID.thread))
        await find(.init("dark"))
        // What began with the words comes before what only mentions them.
        #expect(
            ids(.messages) == [
                .message("about", 1), .message("new", 900), .message("done", 8), .message("old", 70),
            ])
    }

    @Test func oneThatFailsLeavesTheOthersAlone() async {
        server.set("threads/search", .failure(URLError(.timedOut)))
        await find(.init("dark"))
        #expect(searcher.parts[.threads] == .failed("That took too long."))
        #expect(ids(.work)?.count == 1 && !searcher.foundNothing)
    }

    @Test func anOlderServerHasFewerKinds() async {
        for path in ["threads/search", Self.workPath] {
            server.set(path, .failure(ThreadBoard.RequestFailure(status: 404)))
        }
        await find(.init("dark"))
        #expect(ids(.threads) == [.thread("t1")])
        #expect(searcher.parts[.messages] == nil && searcher.parts[.work] == nil)
    }

    @Test func aScopeOrTokenLeavesOutWhatDoesNotBelong() async {
        await find(.init("dark", scope: .settled))
        #expect(ids(.threads) == [] && ids(.messages) == [.message("t2", 3)])
        #expect(searcher.parts[.files] == nil && searcher.parts[.work] == nil)
        await find(.init("dark", tokens: [.project(id: "b", name: "B")]))
        #expect(ids(.threads) == [] && ids(.work) == [])
        await find(.init("dark", tokens: [.unread]))
        #expect(searcher.parts[.work] == nil && searcher.foundNothing)
    }

    @Test func theNextLetterEndsTheSearchBefore() async {
        searcher.pause = .seconds(30)
        let first = Task { await find(.init("da")) }
        await Task.yield()
        first.cancel()
        await first.value
        #expect(server.paths.isEmpty && searcher.parts[.threads]?.isLooking == true)
        searcher.pause = .zero
        await find(.init("dark"))
        let asked = server.paths.count
        #expect(ids(.threads) == [.thread("t1")])
        // Coming back to it asks nothing.
        await find(.init("dark"))
        #expect(server.paths.count == asked)
        await find(.init(""))
        #expect(searcher.parts.isEmpty)
    }

    // MARK: - Projects

    private static func project(_ id: String, led coordinator: String? = nil) -> Finding {
        .project(id, title: MarkedText(id, words: []), coordinatorID: coordinator)
    }

    private func look(for query: Searcher.Query, among projects: @escaping Searcher.FindProjects) async {
        await searcher.search(for: query, known: known, projects: projects, send: server.send)
    }

    @Test func aProjectStandsForItsCoordinator() async {
        await look(for: .init("dark"), among: { _ in [Self.project("a", led: "t1"), Self.project("b")] })
        #expect(FindingKind.allCases.first == .projects)
        #expect(ids(.projects) == [.project("a"), .project("b")])
        #expect(ids(.threads) == [])
        #expect(ids(.messages) == [.message("t1", 40), .message("t2", 3)])
    }

    @Test(arguments: [
        (AppPlaces.Scope.all, [], true), (.open, [], true), (.snoozed, [], false), (.settled, [], false),
        (.all, [SearchToken.project(id: "a", name: "A")], false),
        (.all, [.coordinator(id: "t1", name: "T")], false), (.all, [.week], true),
    ])
    func aFilterMayLeaveTheProjectsOut(_ scope: AppPlaces.Scope, _ tokens: [SearchToken], _ hasThem: Bool) async {
        await look(for: .init("dark", tokens: tokens, scope: scope), among: { _ in [Self.project("a", led: "t1")] })
        #expect((searcher.parts[.projects] != nil) == hasThem)
        if scope == .all, !hasThem { #expect(ids(.threads) == [.thread("t1")]) }
    }

    @Test func projectsAreThereEvenIfTheServerIsNot() async {
        server.set("threads/search", .failure(URLError(.timedOut)))
        await look(for: .init("dark"), among: { _ in [Self.project("b")] })
        #expect(ids(.projects) == [.project("b")])
        await look(for: .init("d"), among: { _ in [Self.project("a")] })
        #expect(ids(.projects) == [.project("a")])
    }

    /// They're above all the rest, which would move away from under a finger.
    @Test func newProjectsComeTogetherWithTheThreads() async throws {
        await look(for: .init("dark"), among: { _ in [] })
        let gate = Gate()
        let send = server.send
        let next = Task {
            await searcher.search(
                for: .init("mode"), known: known, projects: { _ in [Self.project("b")] },
                send: { request in
                    await gate.wait()
                    return try await send(request)
                })
        }
        while !gate.isAwaited { await Task.yield() }
        try await Task.sleep(for: .milliseconds(50))
        #expect(ids(.projects) == [] && ids(.threads) == [.thread("t1")])
        gate.open()
        await next.value
        #expect(ids(.projects) == [.project("b")])
    }

    // MARK: - Suggestions

    private static func words(_ text: String, _ topic: Topic? = nil) -> Suggestion {
        Suggestion(text: text, threads: 4, topic: topic)
    }

    private func find(_ query: Searcher.Query, suggesting suggest: @escaping Searcher.Suggest) async {
        await searcher.search(for: query, known: known, suggest: suggest, send: server.send)
    }

    /// As above, but the suggestions are there first, however busy the Mac is.
    private func findOnceSuggested(_ query: Searcher.Query, _ suggest: @escaping Searcher.Suggest) async {
        let gate = Gate()
        let send = server.send
        await searcher.search(
            for: query, known: known,
            suggest: { text in
                defer { gate.open() }
                return await suggest(text)
            },
            send: { request in
                await gate.wait()
                return try await send(request)
            })
    }

    @Test func suggestsOneTopicAndThreeSearches() async {
        let kites = topic("Kites", ["1"]), sails = topic("Sails", ["2"])
        await findOnceSuggested(.init("dark")) { _ in
            [Self.words("Kites", kites), Self.words("Sails", sails)]
                + ["Dark", "dark mode", "dark theme", "dark logos", "dark cart"].map { Self.words($0) }
        }
        #expect(searcher.suggestions.map(\.text) == ["Kites", "dark mode", "dark theme", "dark logos"])
        // Their numbers are those of all threads.
        await find(.init("dark", scope: .open)) { _ in [Self.words("dark mode")] }
        #expect(searcher.suggestions.isEmpty)
    }

    @Test func aLateSuggestionIsLeftOut() async {
        let gate = Gate()
        await find(.init("dark")) { _ in
            await gate.wait()
            return [Self.words("dark mode")]
        }
        #expect(ids(.threads) == [.thread("t1")], "What's found waits for the suggestions")
        gate.open()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(searcher.suggestions.isEmpty)
    }

    @Test func suggestionsForOtherLettersDoNotCount() async {
        let gate = Gate()
        let first = Task {
            await find(.init("da")) { _ in
                await gate.wait()
                return [Self.words("dawn")]
            }
        }
        while !gate.isAwaited { await Task.yield() }
        first.cancel()
        await first.value
        await findOnceSuggested(.init("dark")) { _ in
            gate.open()
            return [Self.words("dark mode")]
        }
        #expect(searcher.suggestions.map(\.text) == ["dark mode"])
        try? await Task.sleep(for: .milliseconds(50))
        #expect(searcher.suggestions.map(\.text) == ["dark mode"])
        // With other letters they stay until something else is found.
        server.set("threads/search", .failure(URLError(.timedOut)))
        await find(.init("darker")) { _ in [] }
        #expect(searcher.suggestions.isEmpty)
    }
}

/// Holds an answer back.
@MainActor
private final class Gate {
    private(set) var isAwaited = false
    private var isOpen = false

    func open() { isOpen = true }

    func wait() async {
        isAwaited = true
        while !isOpen { await Task.yield() }
    }
}

@MainActor
struct ThreadTopicsTests {
    private static let list = "\(DecisionsAnswer.plugin)/listTopics"
    private static let suggest = "\(DecisionsAnswer.plugin)/suggestSearch"
    private static let kites = """
        {"id":"k","name":"Kites","phrase":"kite","threadIds":["1","2"],"projectIds":["a"],
         "threadsThisWeek":2,"days":[0,0,0,0,0,0,0,0,0,0,0,1,2,2]}
        """
    private let profile = "test-\(UUID())"

    private func answer(_ result: String) -> Result<String, any Error> {
        .success(#"{"ok":true,"result":\#(result)}"#)
    }

    @Test func theLastOnesAreThereFromTheStart() async {
        defer { ThreadTopics.forget(profile) }
        let server = Server([Self.list: answer(#"{"topics":[\#(Self.kites)],"foundAt":1}"#)])
        let topics = ThreadTopics()
        topics.attach(server.send, of: profile)
        #expect(topics.rising.isEmpty)
        await topics.read()
        #expect(topics.rising.map(\.name) == ["Kites"] && topics.rising.first?.days.count == 14)
        await topics.read()
        #expect(server.paths.count == 1, "It asks too often")
        let later = ThreadTopics()
        let offline = Server([Self.list: .failure(URLError(.notConnectedToInternet))])
        later.attach(offline.send, of: profile)
        #expect(later.rising == topics.rising)
        await later.read()
        #expect(later.rising == topics.rising)
        later.attach(offline.send, of: "another")
        #expect(later.rising.isEmpty)
    }

    @Test func aServerWithoutThemIsLeftAlone() async {
        defer { ThreadTopics.forget(profile) }
        let topics = ThreadTopics()
        let new = Server([Self.list: answer(#"{"topics":[\#(Self.kites)],"foundAt":1}"#)])
        topics.attach(new.send, of: profile)
        await topics.read()
        let old = Server([:])
        topics.attach(old.send, of: profile)
        await topics.read()
        #expect(topics.rising.isEmpty, "It still shows those of before")
        #expect(await topics.suggestions(for: "ki").isEmpty)
        await topics.read()
        #expect(old.paths == [Self.list])
        topics.attach(old.send, of: profile)
        #expect(topics.rising.isEmpty)
    }

    @Test func noneAreFoundYet() async {
        defer { ThreadTopics.forget(profile) }
        let topics = ThreadTopics()
        topics.attach(Server([Self.list: answer(#"{"topics":[],"foundAt":null}"#)]).send, of: profile)
        await topics.read()
        #expect(topics.rising.isEmpty)
    }

    @Test func readsSuggestions() async {
        let server = Server([
            Self.suggest: answer(
                #"""
                {"suggestions":[{"text":"Kites","threads":2,"topic":\#(Self.kites)},
                                {"text":"kite","threads":5,"topic":null}]}
                """#)
        ])
        let topics = ThreadTopics()
        topics.attach(server.send, of: nil)
        let suggestions = await topics.suggestions(for: "ki")
        #expect(suggestions.map(\.topic?.id) == ["k", nil] && suggestions.last?.threads == 5)
        server.set(Self.suggest, .failure(URLError(.timedOut)))
        #expect(await topics.suggestions(for: "kit").isEmpty)
        #expect(server.paths.count == 2)
    }
}

@MainActor
struct ThreadArchiveTests {
    @Test func readsPageAfterPage() async {
        func page(_ range: Range<Int>) -> String {
            let rows = range.map { index in
                """
                {"id":"s\(index)","projectId":"a","title":"Old","runtime":{"displayStatus":"idle"},
                 "latestAttentionAt":1,"updatedAt":1,"archivedAt":\(1_700_000_000_000 - index)}
                """
            }
            return "[\(rows.joined(separator: ","))]"
        }
        let server = Server(["threads": .success(page(0..<100))])
        let archive = ThreadArchive()
        await archive.restart(names: ["a": "Shop"], send: server.send)
        #expect(archive.threads.count == 100 && archive.hasMore)
        #expect(archive.horizon == archive.threads.last?.archivedAt)
        // One settled since moved the others down by one.
        server.set("threads", .success(page(99..<130)))
        await archive.more(names: [:], send: server.send)
        #expect(archive.threads.count == 130 && !archive.hasMore && archive.horizon == nil)
        #expect(server.paths.last?.contains("offset=100") == true)
        server.set("threads", .failure(URLError(.notConnectedToInternet)))
        await archive.restart(names: [:], send: server.send)
        #expect(archive.threads.count == 130 && archive.failure != nil)
    }

    /// A list that comes back from a thread is as long as it was, and goes on from there.
    @Test func keepsItsPagesAsItReadsTheLatest() async {
        func page(_ ids: [Int]) -> String {
            let rows = ids.map {
                """
                {"id":"s\($0)","projectId":"a","title":"Old","runtime":{"displayStatus":"idle"},
                 "latestAttentionAt":1,"updatedAt":1,"archivedAt":\(1_700_000_000_000 - $0)}
                """
            }
            return "[\(rows.joined(separator: ","))]"
        }
        func ids(_ range: Range<Int>) -> [String] { range.map { "s\($0)" } }
        let server = Server(["threads": .success(page(Array(0..<100)))])
        let archive = ThreadArchive()
        await archive.restart(names: [:], send: server.send)
        server.set("threads", .success(page(Array(100..<200))))
        await archive.more(names: [:], send: server.send)

        // One was settled since, and another taken up again.
        server.set("threads", .success(page([-1] + (0..<100).filter { $0 != 7 })))
        await archive.restart(keepsPages: true, names: [:], send: server.send)
        #expect(archive.threads.map(\.id) == ["s-1"] + ids(0..<200).filter { $0 != "s7" })
        #expect(archive.hasMore)
        server.set("threads", .success(page(Array(200..<210))))
        await archive.more(names: [:], send: server.send)
        #expect(server.paths.last?.contains("offset=200") == true)
        #expect(archive.threads.count == 210 && !archive.hasMore)
        // The end stays known.
        server.set("threads", .success(page(Array(-1..<99))))
        await archive.restart(keepsPages: true, names: [:], send: server.send)
        #expect(archive.threads.count == 211 && !archive.hasMore)

        // With so many new ones, others may be missing before those that were there.
        server.set("threads", .success(page(Array(-200 ..< -100))))
        await archive.restart(keepsPages: true, names: [:], send: server.send)
        #expect(archive.threads.map(\.id) == ids(-200 ..< -100) && archive.hasMore)
    }

    @Test func readsTheThreadsOfATopicAtOnce() async {
        func rows(_ ids: [String]) -> String {
            let rows = ids.map {
                """
                {"id":"\($0)","projectId":"a","title":"Old","runtime":{"displayStatus":"idle"},
                 "latestAttentionAt":1,"updatedAt":1,"archivedAt":1}
                """
            }
            return "[\(rows.joined(separator: ","))]"
        }
        // An older server sends others, too.
        let server = Server(["threads": .success(rows(["s1", "other", "s2"]))])
        let archive = ThreadArchive()
        let filter = ThreadArchive.Filter(threadIDs: ["s2", "s1", "open"])
        #expect(archive.horizon(for: filter) == .distantFuture && archive.hasMore(for: filter))
        await archive.restart(filter, names: [:], send: server.send)
        #expect(archive.threads.map(\.id) == ["s1", "s2"])
        #expect(archive.horizon(for: filter) == nil && !archive.hasMore(for: filter))
        #expect(server.paths.contains { $0.contains("threadIds=open,s1,s2") && !$0.contains("offset") })
        let another = ThreadArchive.Filter(threadIDs: ["s3"])
        #expect(archive.horizon(for: another) == .distantFuture, "It would show the ones before")
        server.set("threads", .failure(URLError(.notConnectedToInternet)))
        await archive.restart(another, names: [:], send: server.send)
        #expect(archive.failure != nil && archive.horizon(for: another) == nil, "The open ones wait")
        // Without the topic there's more to come again.
        #expect(archive.hasMore(for: .init()))
        server.set("threads", .success("[]"))
        let many = ThreadArchive.Filter(threadIDs: Set((0..<450).map { "t\($0)" }))
        await archive.restart(many, names: [:], send: server.send)
        #expect(server.paths.filter { $0.contains("threadIds=t") }.count == 3)
    }
}

@MainActor
struct RecentSearchesTests {
    @Test func keepsTheLastFiveUntilTheyAreCleared() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json")
        let recents = RecentSearches(file: file)
        for search in ["one", "two", "three", "x", " Two ", "four", "five", "six"] { recents.add(search) }
        #expect(recents.searches == ["six", "five", "four", "Two", "three"])
        #expect(RecentSearches(file: file).searches == recents.searches)
        #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        recents.clear()
        #expect(RecentSearches(file: file).searches.isEmpty)
    }
}

@MainActor
struct ThreadWordsTests {
    private static let method = "\(DecisionsAnswer.plugin)/listWords"
    private let profile = "test-\(UUID())"

    private func answer(_ result: String) -> Result<String, any Error> {
        .success(#"{"ok":true,"result":\#(result)}"#)
    }

    private func knows(_ words: ThreadWords) -> Bool {
        words.known.lost(from: "cdp ", to: "cup ") != nil
    }

    @Test func theLastOnesAreThereFromTheStart() async {
        defer { ThreadWords.forget(profile) }
        let server = Server([Self.method: answer(#"{"words":["cdp"],"foundAt":1}"#)])
        let words = ThreadWords()
        words.attach(server.send, of: profile)
        #expect(!knows(words))
        await words.read()
        #expect(knows(words))
        await words.read()
        #expect(server.paths.count == 1, "It asks too often")
        let later = ThreadWords()
        later.attach(Server([:]).send, of: profile)
        await later.read()
        #expect(knows(later))
        later.attach(nil, of: "another")
        #expect(!knows(later))
    }

    @Test func aServerThatHasNotLookedYetTakesNoneAway() async {
        defer { ThreadWords.forget(profile) }
        let words = ThreadWords()
        words.attach(
            Server([Self.method: answer(#"{"words":["cdp"],"foundAt":1}"#)]).send, of: profile)
        await words.read()
        words.attach(
            Server([Self.method: answer(#"{"words":[],"foundAt":null}"#)]).send, of: profile)
        await words.read()
        #expect(knows(words))
    }
}

struct SearchPickTests {
    @Test func goesFromTheFieldThroughWhatIsOfferedAndBack() {
        let picks: [SearchPick] = [.topic("t1"), .recent("harbor"), .recent("lamp")]
        #expect(SearchPick.step(1, from: nil, in: picks) == .topic("t1"))
        #expect(SearchPick.step(1, from: .topic("t1"), in: picks) == .recent("harbor"))
        #expect(SearchPick.step(1, from: .recent("lamp"), in: picks) == .recent("lamp"), "It leaves the list")
        #expect(SearchPick.step(-1, from: .recent("harbor"), in: picks) == .topic("t1"))
        #expect(SearchPick.step(-1, from: .topic("t1"), in: picks) == nil, "Up doesn't lead to the field")
        #expect(SearchPick.step(-1, from: nil, in: picks) == nil && SearchPick.step(1, from: nil, in: []) == nil)
    }
}
