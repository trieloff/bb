import XCTest

/// The demo server's threads, which can be written to.
enum DemoThread: String {
    case toggle = "Add a dark mode toggle"
    case checkout = "Fix the flaky checkout test"
    case search = "Speed up the search index"

    var title: String { rawValue }

    var id: String {
        switch self {
        case .toggle: "thr_demo00000001"
        case .checkout: "thr_demo00000002"
        case .search: "thr_demo00000003"
        }
    }

    var path: String { "/projects/proj_demo00000001/threads/\(id)" }
}

/// What a thread waits with, by the names stand-in-pending.mjs gives them.
struct Pending: Encodable {
    var asks: [String] = []
    var queue: [String] = []
    var work: [String] = []
    /// What came since the person was there, by the names in stand-in-rows.mjs.
    var rows: [String] = []
    /// Whether its agent works, so that a message steers it or waits.
    var isBusy = false
}

/// What a test begins with; see stand-in-rehearsal.mjs and `Rehearsal`.
private struct Beginning: Encodable {
    var server: String?
    var path = "/"
    var links = ""
    var card: Card?
    var fold = 0.0
    /// Only for a test of what comes once something can't be taken back any more.
    var undoTime: Double?
    var pending: [String: Pending] = [:]
    var leftOut: [String] = []
    /// Whether the server has as many threads as someone who has used bb for long.
    var crowded = false
    /// Whether the server says nothing of what was open.
    var dry = false
    /// Threads that are pinned, in their order.
    var pinned: [String] = []
    var waiting: Waiting
    var talks = false
    var hasLiveActivity = false
    var losesPage = false
    var looks: [String] = []
    var failing: [Failure] = []
}

/// What's in front in the Inbox of `Waiting.queue`.
enum Card: String, Encodable {
    case harbor, cedar, fern, quill, lantern, falcon
    /// The small things, which belong to several threads.
    case you

    private enum Keys: CodingKey { case thread, entry }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Keys.self)
        try values.encode("thr_flock_\(self == .you ? Card.harbor.rawValue : rawValue)", forKey: .thread)
        if self == .you { try values.encode("loose:labels", forKey: .entry) }
    }
}

/// Requests the server doesn't answer as it should, in the order of asking.
struct Failure: Encodable {
    /// A regular expression for the address.
    let path: String
    /// Without one, the connection breaks off.
    var status: Int?
    /// Without a number, all of them.
    var times: Int?
    /// Whether that's what bb's page asks for, and not the app.
    var isForPage = false
}

/// What the server's Decisions plugin has, by the names stand-in-queue.mjs gives.
enum Waiting: String, Encodable {
    /// One of before it had a queue, with several lists.
    case lists
    /// One of everything.
    case queue
    /// Questions with pictures of what they're about: one, three, one that's lost,
    /// and one above answers with pictures of their own.
    case pictures
    /// Only small things to tick off.
    case things
    /// Nothing at all.
    case calm
    /// The server doesn't have the plugin.
    case none
}

/// How many times longer all waits are: more than once on a slow Mac.
private let patience = ProcessInfo.processInfo.environment["BB_PATIENCE"].flatMap(Double.init) ?? 1

/// Looks again and again until it's so. XCTest's own waits look once a second
/// only, and first after one.
@MainActor
func until(within seconds: Double = 5, _ isSo: () throws -> Bool) rethrows -> Bool {
    try until(atMost: seconds * patience, isSo)
}

/// The same where the time is what's tested, so that a slow Mac gets no more of it.
@MainActor
func until(atMost seconds: Double, _ isSo: () throws -> Bool) rethrows -> Bool {
    let end = Date.now.addingTimeInterval(seconds)
    while Date.now < end {
        if try isSo() { return true }
        RunLoop.current.run(until: .now.addingTimeInterval(0.05))
    }
    return try isSo()
}

/// Takes a step so many times at most, and none once it's so.
@MainActor
func step(atMost times: Int, until isSo: () -> Bool, _ step: () -> Void) {
    for _ in 0..<times {
        if isSo() { return }
        step()
    }
}

extension XCUIElement {
    func comes(within seconds: Double = 5) -> Bool { until(within: seconds) { exists } }
    func goes(within seconds: Double = 5) -> Bool { until(within: seconds) { !exists } }

    /// Nil if it's gone, for which `frame` would fail the test. A list may take a
    /// row away and bring it back at any time. XCTest looks for more than two seconds for one
    /// that isn't there, so this asks first.
    var seen: (any XCUIElementSnapshot)? { exists ? try? snapshot() : nil }
    var place: CGRect? { seen?.frame }

    /// Until it has kept its place for a moment.
    func rest() {
        var place = self.place
        var since = Date.now
        _ = until {
            let next = self.place
            if next != place { (place, since) = (next, .now) }
            return Date.now.timeIntervalSince(since) > 0.3
        }
    }
}

/// All tests share a launch of the app. Each begins with a server as new and an
/// app that remembers nothing.
extension SmokeTests {
    private static var isLaunched = false
    /// Whether the app was quit in this run, for which the server's address stands: Xcode starts
    /// the tests anew after one that failed. An iPad's simulator keeps the first keys from an app
    /// begun after that, also from Apple's own.
    var hasQuit: Bool { UserDefaults.standard.string(forKey: "quitWith") == (try? address("BB_SERVER")) }

    /// Begins with the thread or the card in front, or else with a tab: without one named,
    /// the one that lists all threads.
    func begin(
        in thread: DemoThread? = nil, on card: Card? = nil, at tab: String = "Search", waitingWith pending: Pending? = nil,
        leavingItsCardOut isLeftOut: Bool = false, isConnected: Bool = true, links: String = "",
        fold: Double = 0, undoTime: Double? = nil, inACrowd isCrowded: Bool = false, isDry: Bool = false,
        pinning pinned: [String] = [],
        having waiting: Waiting = .lists, talks: Bool = false,
        hasLiveActivity: Bool = false, losingItsPage losesPage: Bool = false,
        looking looks: [String] = [], failing: [Failure] = []
    ) throws {
        let server = try address("BB_SERVER")
        if Self.isLaunched {
            XCTAssertEqual(app.state, .runningForeground, "The app quit after the last test")
        } else {
            try launch(connectedTo: server)
        }
        let id = thread?.id
        let beginning = Beginning(
            server: isConnected ? server : nil, path: thread?.path ?? "/", links: links, card: card, fold: fold,
            undoTime: undoTime.map { $0 * patience }, pending: id.flatMap { id in pending.map { [id: $0] } } ?? [:],
            leftOut: isLeftOut ? id.map { [$0] } ?? [] : [], crowded: isCrowded, dry: isDry,
            pinned: pinned,
            waiting: card == nil ? waiting : .queue, talks: talks, hasLiveActivity: hasLiveActivity, losesPage: losesPage, looks: looks,
            failing: failing)
        struct Answer: Decodable { let hasBegun: Bool }
        let answer = try JSONDecoder().decode(
            Answer.self, from: try ask("start-over", JSONEncoder().encode(beginning)))
        XCTAssertTrue(answer.hasBegun, "The app doesn't begin anew")
        isListAtTop = true
        if thread == nil, card == nil, isConnected { choose(tab: tab) }
    }

    /// Until the keyboard is in the window, with what's above it moved up. XCTest finds it before
    /// that, and what it types puts it away for a second. After it has typed, the system may
    /// also take it for a keyboard of its own and show none at all.
    func waitForKeyboardToSettle() {
        #if !os(visionOS)
            _ = until(within: 2.5) {
                let keyboard = app.keyboards.firstMatch
                return keyboard.exists && keyboard.frame.minY < app.frame.maxY - 50
            }
        #endif
    }

    /// Upright, an iPad has its list over the thread, and only until something was
    /// chosen from it.
    func showList() {
        #if os(iOS)
            let button = app.buttons["Show Sidebar"].firstMatch
            guard UIDevice.current.userInterfaceIdiom == .pad, button.exists else { return }
            button.tap()
            _ = until { !button.exists }
            threads.firstMatch.rest()
        #endif
    }

    /// Takes it away again.
    func uncover() {
        #if os(iOS)
            guard app.buttons["Close sidebar"].firstMatch.exists else { return }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            let button = app.buttons["Show Sidebar"].firstMatch
            XCTAssertTrue(button.comes(within: 5), "The list stays over the thread")
            button.rest()
        #endif
    }

    func choose(tab: String) {
        let button = tabButton(tab)
        #if os(iOS)
            // Until the window has come, neither the list nor the way to it is there.
            if UIDevice.current.userInterfaceIdiom == .pad {
                _ = until { app.buttons["Show Sidebar"].firstMatch.exists || button.exists && button.isHittable }
            }
        #endif
        showList()
        expect(button, "There's no tab “\(tab)”")
        button.tap()
        // What waits is in the middle, not in the list.
        if tab == "Inbox" { uncover() }
        #if os(iOS)
            // An iPad's list goes to the thread that's open.
            if UIDevice.current.userInterfaceIdiom == .pad { isListAtTop = false }
        #endif
    }

    /// By its sign, which is the one thing every device tells of it: back buttons
    /// have the name of a tab, too.
    func tabButton(_ name: String) -> XCUIElement {
        let signs = [
            "Inbox": "tray", "Work": "gearshape",
            "Projects": "folder",
            "Search": "magnifyingglass",
        ]
        return app.buttons[signs[name] ?? name].firstMatch
    }

    /// The app opens the server it kept, as it does for a person.
    private func launch(connectedTo server: String) throws {
        let profile = """
            [{"id":"test","label":"Test","serverURL":"\(server)","mode":"direct"}]
            """
        let hex = Data(profile.utf8).map { String(format: "%02x", $0) }.joined()
        app.launchArguments = [
            "-servers", "<\(hex)>", "-activeServer", "test", "-rehearse", server,
        ]
        if ProcessInfo.processInfo.environment["BB_ANIMATED"] == "1" {
            app.launchArguments += ["-animated", "YES"]
        }
        if ProcessInfo.processInfo.environment["BB_LINGERS"] == "1" {
            app.launchArguments += ["-lingers", "YES"]
        }
        app.launch()
        Self.isLaunched = true
        // The system may bring back only a thread's own window of an earlier run.
        let other = app.buttons["Show in main window"].firstMatch
        if !until(within: 5, { tabButton("Inbox").exists }), other.exists { other.tap() }
        // Or the thread in which a test ended, over an iPad's hidden list.
        if !conversation.exists, !messageBox.exists {
            // Right after the simulator's own start this can take most of a minute.
            expect(tabButton("Inbox"), "The app doesn't open the server it kept", within: 30)
        }
    }

    /// Has the next test launch the app again.
    func quit() {
        app.terminate()
        Self.isLaunched = false
        UserDefaults.standard.set(try? address("BB_SERVER"), forKey: "quitWith")
    }

    /// Asks the stand-in server for something only tests do.
    @discardableResult
    func ask(_ place: String, _ body: Data? = nil) throws -> Data {
        let url = try XCTUnwrap(URL(string: try address("BB_SERVER") + "/stand-in/" + place))
        var request = URLRequest(url: url)
        // Pictures for the simulator's library take their time.
        request.timeoutInterval = 60 * patience
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        let result = Reply()
        URLSession.shared.dataTask(with: request) { data, _, error in
            result.value = error.map { .failure($0) } ?? .success(data ?? Data())
            result.isIn.signal()
        }.resume()
        result.isIn.wait()
        return try XCTUnwrap(result.value).get()
    }

    /// Has the thread wait with something else from now on.
    func change(_ thread: DemoThread, to pending: Pending) throws {
        try ask("pending/\(thread.id)", JSONEncoder().encode(pending))
    }

    /// Has the server fail from now on, until `recover`.
    func fail(_ failure: Failure) throws { try ask("fail", JSONEncoder().encode(failure)) }

    func recover() throws { try ask("recover", Data()) }

    /// The bodies of the requests the server got about what waits, as text.
    func heard() throws -> String { String(decoding: try ask("heard"), as: UTF8.self) }
}

private final class Reply: @unchecked Sendable {
    let isIn = DispatchSemaphore(value: 0)
    var value: Result<Data, any Error>?
}
