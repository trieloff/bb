import Foundation

/// What plays of what bb says, as the Audio plugin's page has it: how much of it was
/// heard, how loud it is, and how much silence to begin with so that uneven delays leave
/// no gaps. bb's voice comes no faster than it speaks, so nothing ever adds to that.
/// Times are seconds on the clock of whatever plays it.
struct Playback {
    /// How often and for how long a reply stopped for want of sound.
    struct Gaps: Equatable {
        var count = 0
        var seconds = 0.0
    }

    private struct Piece {
        let item: String
        let start, length, peak: Double
        var end: Double { start + length }
    }

    private static let leastReserve = 0.2
    private static let mostReserve = 1.0
    /// How much sound there is again before a reply goes on that had none left.
    private static let step = 0.1
    /// Nothing that's under way takes longer. Later than that, whoever speaks made a pause.
    private static let longestDelay = 1.0

    private(set) var reserve: Double
    private(set) var gaps = Gaps()
    private var pieces: [Piece] = []
    private var item = ""
    /// Whether the next piece begins a reply, and may come whenever it likes.
    private var isStart = true
    /// When the first piece of a reply came, and how much of it has come since.
    private var first = 0.0
    private var came = 0.0
    /// How much later than the first one any other came.
    private var latest = 0.0

    /// - Parameter reserve: what the last talk needed. A watch is slower than most.
    init(reserve: Double = 0.4) { self.reserve = min(Self.mostReserve, max(Self.leastReserve, reserve)) }

    /// What comes from now on belongs to this.
    mutating func begin(_ item: String) {
        self.item = item
        isStart = true
    }

    /// Returns when it's to be played.
    /// - Parameter time: when it came, on a clock that never stops.
    mutating func add(length: Double, peak: Double, at now: Double, cameAt time: Double) -> Double {
        let delay = time - first - came
        let isNew = isStart || delay > Self.longestDelay
        if isNew {
            if isStart, came > 0 { learn() }
            (first, came) = (time, 0)
        } else {
            latest = max(latest, delay)
        }
        isStart = false
        came += length
        let end = pieces.last?.end ?? 0
        var start = end
        if end <= now {
            start = now + (isNew ? reserve : Self.step)
            if !isNew {
                gaps = Gaps(count: gaps.count + 1, seconds: gaps.seconds + start - end)
                reserve = min(Self.mostReserve, max(reserve, needed))
            }
        }
        pieces.removeAll { $0.end <= now && $0.item != item }
        pieces.append(Piece(item: item, start: start, length: length, peak: peak))
        return start
    }

    /// Holds as much as the last reply would have needed, and less again bit by bit.
    private mutating func learn() {
        reserve = min(Self.mostReserve, max(Self.leastReserve, reserve * 0.9, needed))
        latest = 0
    }

    private var needed: Double { latest * 1.1 + 0.05 }

    /// Those since this was last asked.
    mutating func takeGaps() -> Gaps? {
        defer { gaps = Gaps() }
        return gaps.count == 0 ? nil : gaps
    }

    /// Stops at once. Returns what was being said and how many seconds of it were heard.
    mutating func stop(at now: Double) -> (item: String, seconds: Double)? {
        defer {
            pieces = []
            isStart = true
        }
        guard let current = pieces.first(where: { $0.end > now })?.item else { return nil }
        let heard = pieces.lazy.filter { $0.item == current }
            .reduce(0) { $0 + min($1.length, max(0, now - $1.start)) }
        return (current, heard)
    }

    /// How loud what's to be heard right now is, from 0 to 1.
    func level(at now: Double) -> Double {
        pieces.first { $0.start <= now && $0.end > now }?.peak ?? 0
    }

    /// Seconds until all that came has been played.
    func remaining(at now: Double) -> Double { max(0, (pieces.last?.end ?? 0) - now) }
}
