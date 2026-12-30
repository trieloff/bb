import Foundation
import WidgetKit

/// What a widget shows at a time.
enum OneCardFace: Equatable, Sendable {
    /// `count` is how many wait in all. `asOf` is there if the server didn't answer
    /// since.
    case card(Attention.Stop, count: Int, asOf: Date?)
    /// Can still be taken back.
    case sent(OneCardMemory.Given, next: Attention.Stop?, left: Int)
    /// The same for small things, which stay on their list for as long.
    case ticked([OneCardMemory.Given], rest: [Attention.Entry])
    case trouble(OneCardMemory.Trouble)
    case calm(Calm)
    /// For too long to go by what was.
    case silent(since: Date?)
    case needs(OneCardMemory.Need)

    struct Calm: Equatable, Sendable {
        /// Of the one coordinator the widget is for.
        var name: String?
        /// How it's doing, in its own words.
        var headline: String?
        var coordinators: Int
        /// "Closed after 1.2 days", for one without words of its own.
        var caption: String?
        /// The week's, of the one or of all.
        var water: WaterLayers?
        let at: Date
    }
}

struct OneCardEntry: TimelineEntry, Equatable {
    let date: Date
    let face: OneCardFace
    var desk = OneCardDesk()
}

/// What a widget shows from now on. All that can be known ahead is in there: how long
/// an answer can be taken back and what comes then, and when it all gets too old. So
/// the server isn't asked for it again.
struct OneCardPlan {
    let entries: [OneCardEntry]
    let asksAgain: Date

    /// WidgetKit reads some 40 to 70 times a day. This is 38, and leaves the rest for
    /// what the app or a push calls for.
    static let dayWait: TimeInterval = 30 * 60
    static let nightWait: TimeInterval = 2 * 60 * 60
    /// If the server didn't answer.
    static let retryWait: TimeInterval = 15 * 60
    static let patience: TimeInterval = 60 * 60
    static let troubleTime: TimeInterval = 8
    /// How often the line of time goes on.
    static let pace: TimeInterval = 15 * 60

    init(
        _ memory: OneCardMemory, only coordinatorID: String?, at now: Date,
        isLarge: Bool = false, isWaterline: Bool = false, calendar: Calendar = .current
    ) {
        let hour = calendar.component(.hour, from: now)
        let usual = hour >= 23 || hour < 6 ? Self.nightWait : Self.dayWait
        if let need = memory.need {
            entries = [.init(date: now, face: .needs(need))]
            asksAgain = now + Self.dayWait
            return
        }
        guard let attention = memory.attention, let readAt = memory.readAt else {
            entries = [.init(date: now, face: .silent(since: nil))]
            asksAgain = now + Self.retryWait
            return
        }
        let isOut = now.timeIntervalSince(readAt) >= Self.patience
        let wait = memory.hasFailed && !isOut ? Self.retryWait : usual
        asksAgain = now + wait
        // What's kept from before a failure doesn't outlive the hour.
        let oldAt = readAt + (memory.hasFailed ? Self.patience : max(Self.patience, wait + 30 * 60))

        let view = OneCardLook(memory, attention, only: coordinatorID, at: now)
        var faces: [OneCardEntry] = []
        let resting = view.resting
        if oldAt <= now {
            faces = [.init(date: now, face: .silent(since: readAt))]
        } else if let trouble = memory.trouble, trouble.at + Self.troubleTime > now {
            faces = [
                .init(date: now, face: .trouble(trouble)),
                .init(date: trouble.at + Self.troubleTime, face: resting),
            ]
        } else if let list = view.ticked {
            faces = ([now] + Set(list.ticks.map { $0.end(from: now) }).sorted()).map { time in
                let ticks = list.ticks.filter { $0.end(from: now) > time }
                return .init(
                    date: time, face: ticks.isEmpty ? resting : .ticked(ticks, rest: list.rest))
            }
        } else if let held = view.held.first {
            faces = [
                .init(
                    date: now,
                    face: .sent(held, next: view.stops.first, left: view.stops.count)),
                .init(date: held.end(from: now), face: resting),
            ]
        } else {
            faces = [.init(date: now, face: resting)]
        }
        if oldAt > now {
            let desk = view.desk(isLarge: isLarge, isWaterline: isWaterline)
            let settled = faces[faces.count - 1].date
            var times: Set<Date> = []
            // "Yesterday" is another day by then.
            if case .card = resting,
                let midnight = calendar.nextDate(
                    after: now, matching: DateComponents(hour: 0, minute: 0),
                    matchingPolicy: .nextTime)
            {
                times.insert(midnight)
            }
            if desk.next?.upNext(at: now).isEmpty == false, isLarge || view.stops.isEmpty {
                times.formUnion(stride(from: settled + Self.pace, to: oldAt, by: Self.pace))
            }
            faces += times.filter { settled < $0 && $0 < oldAt }.sorted().map { .init(date: $0, face: resting) }
            faces = faces.map { .init(date: $0.date, face: $0.face, desk: desk) }
            faces.append(.init(date: oldAt, face: .silent(since: readAt)))
        }
        entries = faces
    }

    static func key(_ coordinatorID: String?) -> String { coordinatorID ?? "all" }

    /// What the widget says once an answer is out, to compare with what the app knows.
    var gist: String {
        let settled = entries.last {
            switch $0.face {
            case .card, .calm, .needs: true
            case .sent, .ticked, .trouble, .silent: false
            }
        }
        return settled?.face.gist ?? ""
    }

    /// The same for what the app has read.
    static func gist(of attention: Attention, only coordinatorID: String?) -> String {
        OneCardLook(OneCardMemory(), attention, only: coordinatorID, at: .now).resting.gist
    }
}

extension OneCardFace {
    /// All of it that matters: not the time.
    var gist: String {
        switch self {
        case .card(let stop, let count, _):
            let entries = stop.entries.map {
                [$0.id, $0.text, $0.detail ?? "", "\($0.waiting)"] + $0.choices.map(\.title)
            }
            return ([stop.kind.rawValue, "\(count)"] + entries.flatMap(\.self))
                .joined(separator: "\u{1F}")
        case .calm(let calm): return "calm \(calm.coordinators)"
        case .needs(let need): return "needs \(need.rawValue)"
        case .sent, .ticked, .trouble, .silent: return ""
        }
    }
}

/// The queue as one widget has it.
private struct OneCardLook {
    let stops: [Attention.Stop]
    /// The answers that can be taken back, the last one first.
    let held: [OneCardMemory.Given]
    private let memory: OneCardMemory
    private let attention: Attention
    private let coordinators: [ServerLink.Coordinator]
    private let coordinatorID: String?
    private let now: Date

    init(_ memory: OneCardMemory, _ attention: Attention, only coordinatorID: String?, at now: Date) {
        // An answer that got through counts, even if the server couldn't be asked since.
        let answered = memory.given.filter { given in memory.readAt.map { given.at > $0 } ?? false }
        let attention = attention.settling(Set(answered.map(\.entryID)))
        let coordinators = memory.coordinators
        self.memory = memory
        self.attention = attention
        self.coordinators = coordinators
        self.coordinatorID = coordinatorID
        self.now = now
        stops = Attention.stops(
            attention.entries.filter { entry in coordinatorID.map(entry.belongs(to:)) ?? true })
        let told = attention.held.map { held in
            memory.given.first { $0.answerID == held.id }
                ?? OneCardMemory.Given(held, among: coordinators)
        }
        held = (told + answered)
            .filter { given in
                given.sendsAt > now
                    && (coordinatorID.map { [given.threadID, given.coordinatorID].contains($0) } ?? true)
            }
            .sorted { $0.sendsAt > $1.sendsAt }
    }

    /// The list on which something was just ticked off, unless more urgent things came.
    var ticked: (ticks: [OneCardMemory.Given], rest: [Attention.Entry])? {
        guard held.first?.thing != nil else { return nil }
        let ticks = held.filter { $0.thing != nil }
        return switch stops.first {
        case .loose(let entries): (ticks, entries)
        case .one: nil
        case nil: (ticks, [])
        }
    }

    func desk(isLarge: Bool, isWaterline: Bool) -> OneCardDesk {
        let next = memory.next(for: coordinatorID, at: now)
        var desk = OneCardDesk(
            attention, stops: stops, next: next, isForOne: coordinatorID != nil,
            one: coordinators.first { $0.id == coordinatorID })
        if isWaterline || isLarge && next?.upNext(at: now).isEmpty != false { desk.water = water }
        desk.asOf = memory.hasFailed ? memory.readAt : nil
        return desk
    }

    private var water: WaterLayers? {
        memory.water.flatMap { WaterLayers($0, of: coordinatorID, at: now) }
    }

    var resting: OneCardFace {
        let asOf = memory.hasFailed ? memory.readAt : nil
        if let stop = stops.first {
            return .card(stop, count: stops.count, asOf: asOf)
        }
        let one = coordinators.first { $0.id == coordinatorID }
        let isFresh = memory.flockReadAt.map { now.timeIntervalSince($0) < 60 * 60 } ?? false
        return .calm(
            .init(
                name: one?.title?.withoutCoordinator, headline: isFresh ? one?.headline : nil,
                coordinators: attention.coordinators.total,
                caption: one.flatMap { Pace(id: $0.id, hours: $0.hours).caption },
                water: water, at: memory.readAt ?? now))
    }
}

/// One of the small things only the person can do, as a row of their list.
struct OneCardThing: Equatable, Sendable, Identifiable {
    let id: Attention.Entry.ID
    let text: String
    let isTicked: Bool
    /// Others can only be done in the app.
    var canTick = true
    /// Where it is in the app.
    let link: URL?

    /// What waits and what was just ticked off, each where it was.
    static func list(_ entries: [Attention.Entry], ticked: [OneCardMemory.Given] = []) -> [Self] {
        let waiting = entries.map { entry in
            (OneCardMemory.Thing(entry), Self(
                id: entry.id, text: entry.short ?? entry.text, isTicked: false,
                canTick: entry.isAnswerable, link: AppLink.inbox(entry)))
        }
        let done = ticked.compactMap { given in
            given.thing.map {
                ($0, Self(id: given.entryID, text: $0.text, isTicked: true, link: nil))
            }
        }
        return (waiting + done)
            .sorted { ($1.0.waiting, $0.0.since, $0.1.id) < ($0.0.waiting, $1.0.since, $1.1.id) }
            .map(\.1)
    }
}

extension OneCardMemory.Given {
    /// Until when it can be taken back. The server's clock may be ahead of this one.
    fileprivate func end(from now: Date) -> Date { min(sendsAt, now + AttentionAnswer.holdTime) }

    /// An answer given elsewhere.
    fileprivate init(_ held: Attention.HeldAnswer, among coordinators: [ServerLink.Coordinator]) {
        self.init(
            answerID: held.id, entryID: held.entryID, threadID: held.threadID,
            name: coordinators.first { $0.id == held.threadID }?.title?.withoutCoordinator ?? "",
            words: held.label.count > 18 ? "Sent" : held.label.withoutColorCode,
            sendsAt: held.sendsAt, at: held.sendsAt - AttentionAnswer.holdTime)
    }
}

extension OneCardEntry {
    /// For the gallery, where nobody's own things belong.
    static let sample: Self = {
        let harbor = Attention.Entry.Coordinator(threadID: "harbor", title: "Harbor")
        var entry = Attention.Entry(
            id: "sample", kind: .question, threadID: "harbor", projectID: "", title: "Harbor",
            coordinator: harbor, since: .now - 180, text: "Which teal for the dark theme?")
        entry.options = [
            .init(value: "lagoon", label: "Lagoon #1FA2C9"),
            .init(value: "teal", label: "Teal #12A594"),
            .init(value: "pine", label: "Pine #1D7F56"),
        ]
        entry.recommended = "teal"
        entry.waiting = 3
        let now = Date.now
        let next = OneCardNext(
            running: [
                .init(threadId: "invoices", title: "Move the invoices", since: now - 60 * 60, hue: 176),
                .init(threadId: "webshop", title: "Webshop", since: now - 40 * 60, hue: 66),
                .init(threadId: "anchor", title: "Anchor", since: now - 105 * 60, hue: 142),
                .init(threadId: "fern", title: "Fern", since: now - 25 * 60, hue: 264),
            ],
            automations: [
                .init(id: "nightly", name: "Nightly", at: now + 100 * 60, threadId: nil),
                .init(id: "measure", name: "Measure", at: now + 165 * 60, threadId: nil),
            ])
        return Self(
            date: now, face: .card(.one(entry), count: 4, asOf: nil),
            desk: .init(
                numbers: [
                    .forYou: 3, .failing: 1, .active: 6, .unread: 4, .issues: 138, .passing: 12, .red: 4,
                    .draft: 26, .merged: 9,
                ], next: next))
    }()
}
