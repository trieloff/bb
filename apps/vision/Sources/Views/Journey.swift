import Foundation

/// What a window has shown, in the order it came, for going back and forward: its threads,
/// and the Inbox with its cards or without any. Coming to one from anywhere adds a step;
/// going back or forward adds none.
struct Journey: Equatable {
    struct Stop: Equatable {
        /// Nil where the Inbox shows something that's no single thread's.
        var thread: ThreadReference?
        var tab: AppTab
        /// Whether it's a card in the Inbox: with what the thread waits for, or without a
        /// thread, the one with the loose ends.
        var isCard = false
        /// What the Inbox had in front of what the thread waits for.
        var entry: Attention.Entry.ID?

        /// The Inbox with nothing in front, as nothing waits or it isn't known yet.
        static let inbox = Stop(tab: .inbox)

        var isLooseEnds: Bool { thread == nil && isCard }

        /// The Inbox shows a thread for what it waits for, which is another place. Of the
        /// lists it stands beside, the last one counts.
        func isPlace(of other: Stop) -> Bool {
            thread?.threadID == other.thread?.threadID && (tab == .inbox) == (other.tab == .inbox)
                && isCard == other.isCard
        }
    }

    private(set) var stops: [Stop] = []
    /// Where the window is, or was last.
    private(set) var index = 0
    /// Whether it shows none of them now, but a list.
    private(set) var isAway = true
    /// Threads that were put away or deleted since. They're passed over, and there again
    /// once that's taken back.
    private(set) var gone: Set<String> = []
    private var seen: Set<String> = []
    /// Each thread once, the last one first.
    private(set) var recent: [ThreadReference] = []

    private static let most = 100
    private static let mostRecent = 30
    /// How many places a button lists.
    private static let mostListed = 12

    var here: Stop? { isAway || stops.isEmpty ? nil : stops[index] }

    /// - Parameter cameByItself: whether the Inbox put it in front. Where nothing was, that's
    ///   no step, and neither is nothing after the loose ends.
    mutating func visit(_ stop: Stop?, cameByItself: Bool = false) {
        guard let stop else { return isAway = true }
        isAway = false
        remember(stop)
        if stops.indices.contains(index) {
            let here = stops[index]
            let isSameInbox = cameByItself && (here == .inbox || here.isLooseEnds && stop == .inbox)
            if here.isPlace(of: stop) || isSameInbox { return stops[index] = stop }
            stops.removeSubrange((index + 1)...)
        }
        stops.append(stop)
        stops.removeFirst(max(0, stops.count - Self.most))
        index = stops.count - 1
    }

    private mutating func remember(_ stop: Stop) {
        guard let thread = stop.thread, !stop.isCard else { return }
        recent.removeAll { $0.threadID == thread.threadID }
        recent.insert(thread, at: 0)
        recent.removeLast(max(0, recent.count - Self.mostRecent))
    }

    /// Those of earlier, after a launch.
    mutating func recall(_ threads: [ThreadReference]) { recent = threads }

    /// Takes note of the threads there are. One that was never among them, such as one
    /// archived long ago, isn't missed either.
    mutating func note(_ threads: Set<String>) {
        let own = Set(stops.compactMap(\.thread?.threadID) + recent.map(\.threadID))
        seen.formUnion(own.intersection(threads))
        gone = own.intersection(seen).subtracting(threads)
    }

    /// Where a button leads, the nearest first.
    var behind: [Int] { ways(along: stride(from: isAway ? index : index - 1, through: 0, by: -1)) }
    var ahead: [Int] { ways(along: stride(from: index + 1, to: stops.count, by: 1)) }

    private func ways(along way: StrideThrough<Int>) -> [Int] { ways(Array(way)) }
    private func ways(along way: StrideTo<Int>) -> [Int] { ways(Array(way)) }

    private func ways(_ way: [Int]) -> [Int] {
        var last = here
        var ways: [Int] = []
        for index in way where stops.indices.contains(index) && ways.count < Self.mostListed {
            let stop = stops[index]
            let isGone = stop.thread.map { gone.contains($0.threadID) } ?? false
            guard !isGone, last.map(stop.isPlace) != true else { continue }
            ways.append(index)
            last = stop
        }
        return ways
    }

    /// - Parameter stop: where the thread is now, if it isn't there any more.
    mutating func go(to index: Int, as stop: Stop? = nil) {
        guard stops.indices.contains(index) else { return }
        self.index = index
        isAway = false
        if let stop { stops[index] = stop }
        remember(stops[index])
    }
}

extension AppPlaces {
    /// Whether the window has the buttons for it. Beside its list, a thread has the bar
    /// to itself; elsewhere the system's own button leads back.
    var hasJourneyButtons: Bool {
        #if targetEnvironment(macCatalyst)
            true
        #else
            hasFloatingSidebars
        #endif
    }

    /// What's in view, as a step on the way.
    var stop: Journey.Stop? {
        let entry = tab == .inbox && !isInboxAway ? entryInInbox : nil
        if let thread { return .init(thread: thread, tab: tab, entry: entry) }
        guard tab == .inbox, !isStacked else { return nil }
        if hasLooseEnds { return .init(tab: .inbox, isCard: true) }
        return cardInInbox.map { .init(thread: $0, tab: .inbox, isCard: true, entry: entry) } ?? .inbox
    }

    enum Turn { case back, forward }

    func ways(_ turn: Turn) -> [Int] { turn == .back ? journey.behind : journey.ahead }

    func go(_ turn: Turn) {
        // What lies over the thread goes first.
        if turn == .back, page != nil { return page = nil }
        if let index = ways(turn).first { go(to: index) }
    }
}
