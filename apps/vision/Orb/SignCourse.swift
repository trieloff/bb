import Foundation

/// What the sign of the button to talk shows, and for how long. It only knows what it's told and
/// when: the time is in seconds, from any beginning.
struct SignCourse: Equatable {
    enum Doing: Equatable, Sendable { case rest, typing, thinking, calling, writing }

    /// What the thread's agent does right now.
    struct News: Equatable, Sendable {
        var isWorking = false
        /// The calls that run.
        var running: Set<String> = []
        /// The last one there is, running or not: a short one may be over before anyone hears of it.
        /// It's known at rest, too, or the last turn's would seem to be a new one as the next begins.
        var lastCall: String?
        /// The answer being written, and how long it is by now.
        var answer: String?
        var written = 0
    }

    /// How long a state stays at least.
    static let least = 0.6
    /// How long it waits for a next call.
    static let nextCall = 0.5
    static let lastWords = 0.9
    static let lastKey = 1.2
    /// How many calls it shows at once.
    static let most = 4
    /// Swells of an answer come no faster than this, however fast the words do.
    private static let swellTime = 0.3
    /// How much is a few words.
    private static let swellSize = 10

    private(set) var doing = Doing.rest
    /// How many keys were pressed, calls begun and swells written so far.
    private(set) var keys = 0
    private(set) var begun = 0
    private(set) var swells = 0
    /// How large the last ones are, from 0 to 1, the newest last.
    private(set) var sizes: [Double] = []

    private var news = News()
    /// Every call it heard of. When a turn folds, or a row goes, one of these is the last again.
    private var known: Set<String> = []
    private var now: Double
    private var since: Double
    private var keyed = -Double.infinity
    private var called = -Double.infinity
    private var ended = -Double.infinity
    private var wrote = -Double.infinity
    private var swelled = -Double.infinity
    private var unshown = 0

    /// It's in the middle of what goes on at once.
    init(_ news: News = News(), at time: Double) {
        (self.news, now, since) = (news, time, time)
        note(news)
        if !news.running.isEmpty { called = time }
        if news.answer != nil { wrote = time }
        doing = wanted
        if doing == .writing { (swells, sizes) = (3, [0.5, 0.9, 0.6]) }
    }

    // MARK: - What it's told

    mutating func hear(_ next: News, at time: Double) {
        step(to: time)
        guard next != news else { return }
        let before = news
        news = next
        if note(next), next.isWorking {
            begun += 1
            called = now
            if next.running.isEmpty { ended = now }
        } else if next.running.isEmpty, !before.running.isEmpty {
            ended = now
        }
        let more = next.answer == nil ? 0 : next.written - (next.answer == before.answer ? before.written : 0)
        if more > 0 {
            wrote = now
            unshown += more
        }
        if next.answer == nil { unshown = 0 }
        step(to: time)
    }

    /// Whether there's a call among them that's new.
    @discardableResult
    private mutating func note(_ news: News) -> Bool {
        let before = known.count
        known.formUnion(news.running)
        if let last = news.lastCall { known.insert(last) }
        return known.count > before
    }

    mutating func press(at time: Double) {
        step(to: time)
        keys += 1
        keyed = now
        step(to: time)
    }

    // MARK: - What it shows

    /// How many calls it shows; none while it waits for the next.
    var calls: Int {
        guard doing == .calling else { return 0 }
        if !news.running.isEmpty { return min(Self.most, news.running.count) }
        // One that was over at once is seen all the same.
        return now < max(called, since) + Self.least ? 1 : 0
    }

    /// How many run, for who hears it rather than sees it.
    var running: Int { max(1, news.running.count) }

    private var wanted: Doing {
        guard news.isWorking else { return now < keyed + Self.lastKey ? .typing : .rest }
        if !news.running.isEmpty || now < max(ended + Self.nextCall, called + Self.least) { return .calling }
        return now < wrote + Self.lastWords ? .writing : .thinking
    }

    mutating func step(to time: Double) {
        now = max(now, time)
        let next = wanted
        // Only the person's own keys are answered at once.
        if next != doing, doing == .rest || next == .typing || now >= since + Self.least {
            (doing, since) = (next, now)
        }
        if doing == .writing, unshown > 0, now >= swelled + Self.swellTime,
            unshown >= Self.swellSize || now >= wrote + Self.swellTime
        {
            swells += 1
            sizes = sizes.suffix(5) + [min(1, 0.2 + Double(unshown) / 50)]
            (unshown, swelled) = (0, now)
        }
    }

    /// When it may show something else without being told anything; nil if it never does.
    var next: Double? {
        var times = [
            since + Self.least, keyed + Self.lastKey, called + Self.least, ended + Self.nextCall, wrote + Self.lastWords,
        ]
        if unshown > 0 { times += [swelled + Self.swellTime, wrote + Self.swellTime] }
        return times.filter { $0 > now }.min()
    }
}
