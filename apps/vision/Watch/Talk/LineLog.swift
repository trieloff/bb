import Foundation

/// How a line held, for the person to read and to share.
struct LineLog: Codable, Equatable, Sendable {
    enum Way: String, Codable, Sendable, CaseIterable {
        /// The watch lets an app that streams sound keep a socket.
        case sound = "Sound"
        /// So it does one with a call of the system's.
        case call = "Call"
    }

    struct Event: Codable, Equatable, Sendable {
        /// Seconds since it began.
        let at: Double
        let what: String
    }

    let way: Way
    let began: Date
    private(set) var events: [Event] = []
    private(set) var length = 0.0
    /// How often the connection went, and for how long altogether.
    private(set) var breaks = 0
    private(set) var silence = 0.0
    /// How often the wrist went down, and for how long altogether.
    private(set) var lowered = 0
    private(set) var down = 0.0
    /// The slowest answer of the server to "are you there", in seconds.
    private(set) var slowest = 0.0
    private var brokenAt: Double?
    private static let connected = "Connected"
    private var loweredAt: Double?

    init(way: Way, began: Date = .now) {
        self.way = way
        self.began = began
    }

    mutating func note(_ what: String, at time: Date = .now) {
        length = max(length, time.timeIntervalSince(began))
        events.append(Event(at: time.timeIntervalSince(began), what: what))
    }

    mutating func isConnected(_ isConnected: Bool, _ why: String? = nil, at time: Date = .now) {
        let now = time.timeIntervalSince(began)
        if isConnected {
            guard let start = brokenAt else { return note(Self.connected, at: time) }
            brokenAt = nil
            silence += now - start
            note("Back after \(Self.seconds(now - start))", at: time)
        } else if brokenAt == nil {
            brokenAt = now
            breaks += 1
            note("Broke: \(why ?? "no reason given")", at: time)
        }
    }

    mutating func isLowered(_ isLowered: Bool, at time: Date = .now) {
        let now = time.timeIntervalSince(began)
        if isLowered, loweredAt == nil {
            loweredAt = now
            lowered += 1
            note("Wrist down", at: time)
        } else if !isLowered, let start = loweredAt {
            loweredAt = nil
            down += now - start
            note("Wrist up", at: time)
        }
    }

    /// How to try the next one: another way if this one didn't hold.
    var nextWay: Way {
        let hasConnected = events.contains { $0.what == Self.connected }
        return switch way {
        // Without a connection it goes on as a call by itself, unless the reason was another.
        case .sound: hasConnected && breaks >= 3 ? .call : .sound
        case .call: hasConnected ? .call : .sound
        }
    }

    mutating func answered(after delay: Double) { slowest = max(slowest, delay) }

    mutating func end(_ why: String, at time: Date = .now) {
        let now = time.timeIntervalSince(began)
        if let start = brokenAt { silence += now - start }
        if let start = loweredAt { down += now - start }
        (brokenAt, loweredAt) = (nil, nil)
        note("Over: \(why)", at: time)
    }

    static func times(_ count: Int) -> String { count == 1 ? "once" : "\(count) times" }
    static func seconds(_ time: Double) -> String { String(format: "%.1f s", time) }
    static func clock(_ time: Double) -> String {
        String(format: "%d:%02d", Int(time) / 60, Int(time) % 60)
    }

    /// The answer in a few lines.
    var summary: [String] {
        [
            "\(way.rawValue), \(Self.clock(length))",
            breaks == 0 ? "Never broke" : "Broke \(Self.times(breaks)), \(Self.seconds(silence))",
            lowered == 0 ? "Wrist never down" : "Wrist down \(Self.times(lowered)), \(Self.clock(down))",
            "Slowest answer \(Self.seconds(slowest))",
        ]
    }

    /// Everything, with nothing in it that was said.
    var text: String {
        (["\(Word.app) on Apple Watch, \(began.formatted(date: .abbreviated, time: .shortened))"] + summary
            + events.map { "\(Self.clock($0.at)) \($0.what)" }).joined(separator: "\n")
    }
}
