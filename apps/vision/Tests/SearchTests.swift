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
    private static func row(_ id: String, _ title: String, archivedAt: String = "null") -> String {
        """
        {"id":"\(id)","projectId":"a","title":"\(title)","runtime":{"displayStatus":"idle"},
         "latestAttentionAt":1800000000000,"lastReadAt":1800000000000,"updatedAt":0,"archivedAt":\(archivedAt)}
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
        let server = Server([
            "threads": .success(page(0..<100)), "threads/count": .success(#"{"total":3204}"#),
        ])
        let archive = ThreadArchive()
        await archive.restart(names: ["a": "Shop"], send: server.send)
        #expect(archive.total == 3204 && archive.threads.count == 100 && archive.hasMore)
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
struct SignalsScriptTests {
    private static let page = """
        <script>
        var real = window.WebSocket;
        var chat = new WebSocket("ws://127.0.0.1:9/elsewhere");
        var socket = new WebSocket("ws://127.0.0.1:9/ws");
        socket.onmessage = function (event) { window.heard = event.data };
        </script>
        <button aria-label="Show right panel" aria-expanded="false"
          onclick="this.setAttribute('aria-expanded', 'true')"></button>
        """
    private static let open = "await __bbVisionSignals.openFile('p', 't', 'src/a.ts')"

    @Test func tellsOnlyThisPageToShowAFile() async throws {
        let page = try await ScriptedPage(Self.page, scripts: "toolbar", "panel", "signals")
        #expect(try await page.run("result = \(Self.open)") == "false")
        let heard = try await page.run(
            """
            Object.defineProperty(socket, "readyState", { value: 1 });
            var shows = \(Self.open);
            result = window.heard + shows + (real.OPEN === 1 && socket instanceof WebSocket)
            """)
        #expect(
            heard == """
                {"type":"thread-open","projectId":"p","threadId":"t","split":"replace",\
                "file":{"source":"workspace","path":"src/a.ts","lineNumber":null}}truetrue
                """)
    }
}
