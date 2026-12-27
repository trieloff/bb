import Foundation

#if os(iOS) && !targetEnvironment(macCatalyst)
    import ActivityKit

    /// What the Live Activity is about, for as long as it's there. The watch app's
    /// Info.plist names this type, so that a tap on the watch opens the app there.
    struct FlockAttributes: ActivityAttributes {
        typealias ContentState = FlockState

        let serverID: String
        /// In seconds since 1970. iOS ends it eight hours later.
        let startedAt: Int
    }
#endif

/// What the Live Activity shows, small enough for a push: at most 4 KB of JSON.
/// `push/` writes the same on the Mac, and both read `push/samples/states.json`
/// in their tests. Change them together.
struct FlockState: Codable, Hashable, Sendable {
    /// When the server said so, in seconds since 1970.
    var asOf: Int
    /// The one that asks. The words for it, and what can be answered, come from
    /// the same code as in the app.
    var card: Thing?
    /// The answer that can be taken back. The card is then the next one.
    var undo: Undo?
    /// Whether the last answer didn't get through.
    var isUnsent: Bool?
    /// How many cards there are, one after the other.
    var waiting = 0
    var working = 0
    /// Nil where the server doesn't know.
    var failing: Int?
    var open: Int?
    var draft: Int?
    var issues: Int?
    /// See `Line`. As JSON it's base64.
    var lines = Data()

    /// `Attention.Entry` without what there's no room for.
    struct Thing: Codable, Hashable, Sendable {
        let id: String
        let kind: String
        let thread: String
        let project: String
        /// Who asks; a coordinator, if `coordinator` has its thread.
        let name: String
        var coordinator: String?
        let since: Int
        /// What it's about, in few words if there are any.
        let what: String
        var waiting: Int?
        /// The suggested answer, unless it's too long to read on a button.
        var answer: Answer?
        /// How many small things lie on this card, if it's more than one.
        var things: Int?

        struct Answer: Codable, Hashable, Sendable {
            let value: String
            let label: String
        }
    }

    struct Undo: Codable, Hashable, Sendable {
        let answer: String
        /// "Teal sent"
        let text: String
        let until: Int
        /// Whose line it is; see `Line.mark`.
        var line: Int?
    }

    /// One coordinator in 17 bytes: two to know it by, one for what it does and
    /// one for each of the last 14 days.
    struct Line: Equatable, Sendable {
        let mark: UInt16
        var state: Pace.State
        let days: [UInt8]
    }
}

// MARK: - From the queue

extension FlockState {
    static let mostLines = 100
    static let longestText = 90
    static let longestName = 40
    static let longestAnswer = 26

    init(_ attention: Attention, paces: [Pace], at now: Date) {
        asOf = Int(now.timeIntervalSince1970)
        read(attention)
        write(paces.prefix(Self.mostLines).map(Line.init))
    }

    /// All but the lines.
    private mutating func read(_ attention: Attention) {
        let stops = attention.stops
        card = stops.first.flatMap(Thing.init)
        waiting = stops.count
        working = attention.coordinators.working
        failing = attention.pulls?.failing
        open = attention.pulls?.open
        draft = attention.pulls?.draft
        issues = attention.issues
    }

    /// The same lines with what the server says now. Whoever just got an answer
    /// goes to work.
    func updated(with attention: Attention, answered: Int? = nil, at now: Date) -> Self {
        var next = self
        next.asOf = Int(now.timeIntervalSince1970)
        next.undo = nil
        next.isUnsent = nil
        next.read(attention)
        var wants: [Int: Attention.Entry.Kind] = [:]
        for entry in attention.entries.sorted(by: Attention.Entry.comesBefore) {
            for id in [entry.threadID, entry.coordinator?.threadID].compactMap(\.self)
            where wants[Line.mark(of: id)] == nil {
                wants[Line.mark(of: id)] = entry.kind
            }
        }
        next.write(
            flock.map { line in
                var line = line
                if let kind = wants[Int(line.mark)] {
                    line.state = .waiting(kind)
                } else if Int(line.mark) == answered {
                    line.state = .working
                } else if case .waiting = line.state {
                    line.state = .resting
                }
                return line
            })
        return next
    }

    private mutating func write(_ flock: [Line]) { lines = Data(flock.flatMap(\.bytes)) }

    var flock: [Line] {
        let bytes = [UInt8](lines)
        return stride(from: 0, to: bytes.count, by: Line.size).compactMap {
            Line(bytes: bytes[$0..<min($0 + Line.size, bytes.count)])
        }
    }

    var paces: [Pace] { flock.map(\.pace) }

    /// The line of the one that asks.
    var asking: Int? { card.map { Line.mark(of: $0.coordinator ?? $0.thread) } }

    /// Whether it says the same, whenever that was.
    func isSame(as other: Self) -> Bool {
        var other = other
        other.asOf = asOf
        return self == other
    }
}

extension FlockState.Thing {
    init?(_ stop: Attention.Stop) {
        guard let entry = stop.entries.first else { return nil }
        id = entry.id
        kind = entry.kind.rawValue
        thread = entry.threadID
        project = entry.projectID
        name = entry.name.cut(to: FlockState.longestName)
        coordinator = entry.coordinator?.threadID
        since = Int(entry.since.timeIntervalSince1970)
        what = (entry.short ?? entry.text).inOneLine.cut(to: FlockState.longestText)
        waiting = entry.waiting > 0 ? entry.waiting : nil
        things = stop.entries.count > 1 ? stop.entries.count : nil
        let suggested = entry.options.first { $0.value == entry.recommended }
        if let suggested, entry.kind == .question, !entry.multiSelect,
            (entry.questions?.count ?? 0) < 2,
            suggested.label.withoutColorCode.count <= FlockState.longestAnswer
        {
            answer = Answer(value: suggested.value, label: suggested.label)
        } else if entry.kind == .plan, entry.options.contains(where: { $0.value == "allow" }) {
            answer = Answer(value: "allow", label: "")
        }
    }

    /// With what's needed to say it in the app's words and to answer it. Nil for a
    /// kind only a newer version knows.
    var entry: Attention.Entry? {
        guard let kind = Attention.Entry.Kind(rawValue: kind) else { return nil }
        var entry = Attention.Entry(
            id: id, kind: kind, threadID: thread, projectID: project, title: name,
            since: Date(timeIntervalSince1970: Double(since)), text: what)
        entry.coordinator = coordinator.map { .init(threadID: $0, title: name) }
        entry.waiting = waiting ?? 0
        entry.recommended = answer?.value
        entry.options = answer.map { [.init(value: $0.value, label: $0.label)] } ?? []
        return entry
    }

    /// The one answer that can be given from here; nil if that takes the app.
    var choice: (choice: AttentionChoice, answer: AttentionAnswer)? {
        guard things == nil, let choice = entry?.mainChoice, case .answer(let answer) = choice.effect
        else { return nil }
        return (choice, answer)
    }
}

// MARK: - Lines

extension FlockState.Line {
    static let days = 14
    static let size = 3 + days

    init(_ pace: Pace) {
        mark = UInt16(Self.mark(of: pace.id))
        state = pace.state
        let latest = pace.hours.suffix(Self.days).map(Self.byte)
        days = Array(repeating: 0, count: Self.days - latest.count) + latest
    }

    init?(bytes: ArraySlice<UInt8>) {
        guard bytes.count == Self.size else { return nil }
        let bytes = Array(bytes)
        mark = UInt16(bytes[0]) << 8 | UInt16(bytes[1])
        state = Self.state(of: bytes[2])
        days = Array(bytes[3...])
    }

    var bytes: [UInt8] { [UInt8(mark >> 8), UInt8(mark & 255), Self.byte(of: state)] + days }

    var pace: Pace { Pace(id: "\(mark)", hours: days.map(Self.hours), state: state) }

    /// FNV-1a, folded to two bytes. A whole id takes twice what the days do.
    static func mark(of id: String) -> Int {
        let hash = id.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        return Int(hash >> 16 ^ hash & 0xFFFF)
    }

    /// 0 for a day without a value, or else from six minutes to a hundred hours, each
    /// step as many times longer as the one before.
    static func byte(_ hours: Double?) -> UInt8 {
        guard let hours else { return 0 }
        return UInt8(1 + ((log10(min(100, max(0.1, hours))) + 1) / 3 * 254).rounded())
    }

    static func hours(_ byte: UInt8) -> Double? {
        byte == 0 ? nil : pow(10, Double(byte - 1) / 254 * 3 - 1)
    }

    /// In the order the server's sender has them too. New ones go to the end.
    private static let kinds: [Attention.Entry.Kind] = [
        .stuck, .failed, .question, .secret, .approval, .plan, .ready, .loose,
    ]

    private static func byte(of state: Pace.State) -> UInt8 {
        switch state {
        case .resting: 0
        case .working: 1
        case .waiting(let kind): UInt8(2 + (kinds.firstIndex(of: kind) ?? 0))
        }
    }

    private static func state(of byte: UInt8) -> Pace.State {
        switch Int(byte) {
        case 1: .working
        case 2..<(2 + kinds.count): .waiting(kinds[Int(byte) - 2])
        default: .resting
        }
    }
}

extension String {
    /// "Teal #12A594" is Teal where the colour itself shows, or doesn't matter.
    var withoutColorCode: String {
        let rest = replacing(/\(?#[0-9A-Fa-f]{6}\b\)?/, with: "").inOneLine
        return rest.isEmpty ? self : rest
    }

    fileprivate var inOneLine: String {
        split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    fileprivate func cut(to length: Int) -> String {
        count > length ? prefix(length - 1) + "…" : self
    }
}
