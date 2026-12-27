import Foundation

/// What plays of what bb says, as the Audio plugin's page has it: how much of it was
/// heard, how loud it is, and how much silence to begin with so that uneven delays leave
/// no gaps. Times are seconds on any one clock.
struct Playback {
    private struct Piece {
        let item: String
        let start, length, peak: Double
        var end: Double { start + length }
    }

    private static let leastReserve = 0.2
    private static let mostReserve = 0.8
    /// How much more a gap asks for at least.
    private static let step = 0.1

    private(set) var reserve = leastReserve
    private(set) var gaps = 0
    private var pieces: [Piece] = []
    private var item = ""
    /// Whether the next piece begins a reply, and may come whenever it likes.
    private var isStart = true

    /// What comes from now on belongs to this.
    mutating func begin(_ item: String) {
        self.item = item
        isStart = true
    }

    /// Returns how long to be silent before it.
    mutating func add(length: Double, peak: Double, at now: Double) -> Double {
        let end = pieces.last?.end ?? 0
        let pause = end > now ? 0 : pause(late: now - end)
        isStart = false
        pieces.removeAll { $0.end <= now && $0.item != item }
        pieces.append(Piece(item: item, start: max(end, now) + pause, length: length, peak: peak))
        return pause
    }

    private mutating func pause(late: Double) -> Double {
        if isStart {
            reserve = max(Self.leastReserve, reserve * 0.9)
        } else {
            reserve = min(Self.mostReserve, reserve + max(late, Self.step))
            gaps += 1
        }
        return reserve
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
