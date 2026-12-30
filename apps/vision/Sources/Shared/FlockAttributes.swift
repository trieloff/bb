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
    /// The week's water; see `WaterLayers`. As JSON it's base64. Nil from a server that
    /// doesn't say it, or doesn't know yet.
    var water: Data?
    /// How much is open in all: issues, pull requests and threads.
    var backlog: Int?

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
        /// How the thread looks, and its coordinator, if the server says it.
        var cover: Cover?
        var coordinatorCover: Cover?
        /// How many small things lie on this card, if it's more than one.
        var things: Int?

        struct Cover: Codable, Hashable, Sendable {
            let hue: Int
            var picture: String?
            /// In seconds since 1970. An older server has nothing else for the drawing to go by.
            var createdAt: Int?
            /// Those it's written in, in tenths.
            var languages: [String: Int]?

            init?(_ look: ThreadLook?) {
                guard let look else { return nil }
                (hue, picture) = (look.hue, look.picture)
                createdAt = look.createdAt.map { Int($0 / 1000) }
                languages = look.languages?.tenths
            }

            func look(of threadID: String) -> ThreadLook {
                ThreadLook(
                    threadID: threadID, hue: hue, picture: picture, createdAt: createdAt.map { Double($0) * 1000 },
                    languages: languages.map(Languages.init(tenths:)))
            }
        }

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
    }
}

// MARK: - From the queue

extension FlockState {
    static let longestText = 90
    static let longestName = 40
    static let longestAnswer = 26

    init(_ attention: Attention, water: WaterNews? = nil, at now: Date) {
        asOf = Int(now.timeIntervalSince1970)
        read(attention)
        self.water = water?.layers.bytes
        backlog = water?.backlog
    }

    /// All but the water.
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

    /// The same water with what the server says now.
    func updated(with attention: Attention, at now: Date) -> Self {
        var next = self
        next.asOf = Int(now.timeIntervalSince1970)
        next.undo = nil
        next.isUnsent = nil
        next.read(attention)
        return next
    }

    var layers: WaterLayers? { WaterLayers(bytes: water) }

    /// Whether it says the same, whenever that was. The water goes on all the time, and
    /// comes along with what's new.
    func isSame(as other: Self) -> Bool {
        var other = other
        other.asOf = asOf
        if water != nil, other.water != nil { (other.water, other.backlog) = (water, backlog) }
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
        cover = Cover(entry.look)
        coordinatorCover = Cover(entry.coordinator?.look)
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
        entry.look = cover?.look(of: thread)
        entry.coordinator = coordinator.map {
            .init(threadID: $0, title: name, look: coordinatorCover?.look(of: $0))
        }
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
