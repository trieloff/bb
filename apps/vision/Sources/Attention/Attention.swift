import Foundation

/// All that waits for the person, in the order to go through it.
///
/// Nothing in this folder knows the rest of the app: widgets show the same.
struct Attention: Equatable, Sendable {
    /// What waits, but only what's for `device`. All numbers count these.
    var entries: [Entry] = []
    /// What can only be done on others.
    var elsewhere: [Entry] = []
    /// Where it's shown.
    var device = Device.current
    /// Answers given that can still be taken back.
    var held: [HeldAnswer] = []
    /// What the person put off, the next to come back first. Nil where the server
    /// can only put off whole threads.
    var later: [PutOff]?
    var coordinators = Coordinators()
    /// Nil where it isn't known, as for projects without a repository.
    var pulls: Pulls?
    var issues: Int?
    var mergedLastHour: Int?
    var mergedLastDay: Int?

    struct Coordinators: Equatable, Sendable, Decodable {
        var total = 0
        var working = 0
    }

    struct Pulls: Equatable, Sendable, Decodable {
        let open: Int
        let draft: Int
        let failing: Int
        /// Open ones whose checks passed; nil where the server doesn't say.
        var passing: Int?
        /// Those that are in `draft` and `failing`; nil where the server doesn't say.
        var draftFailing: Int?
    }

    struct HeldAnswer: Equatable, Sendable, Identifiable {
        let id: String
        let entryID: Entry.ID
        let threadID: String
        /// What was answered, in a few words.
        let label: String
        let sendsAt: Date
    }

    struct PutOff: Equatable, Sendable, Identifiable {
        let entry: Entry
        let until: Date
        var id: Entry.ID { entry.id }
    }

    /// One thing that waits.
    struct Entry: Equatable, Sendable, Identifiable {
        enum Kind: String, Sendable, Decodable, CaseIterable {
            case stuck, failed, question, secret, approval, plan, ready, loose
        }

        struct Coordinator: Equatable, Sendable {
            let threadID: String
            let title: String
            /// Nil from a server that doesn't say.
            var look: ThreadLook?
        }

        struct Option: Equatable, Sendable, Decodable, Identifiable {
            let value: String
            let label: String
            var description: String?
            /// An address, or a file on the thread's machine.
            var image: String?
            /// What that is. Nil from a server that only has pictures.
            var kind: Showing?
            /// How long a recording is, if the server knows it.
            var seconds: Double?
            var id: String { value }

            var showing: Showing { kind ?? image.map(Showing.init(onCard:)) ?? .picture }
            /// Whether it's one to look at.
            var isPictured: Bool { image != nil && showing != .recording }
            var isRecording: Bool { image != nil && showing == .recording }
        }

        /// A picture of what a question is about, or a recording.
        struct ContextImage: Hashable, Sendable, Decodable {
            struct Size: Hashable, Sendable, Decodable {
                let width, height: Double
            }

            /// An address, or a file on the thread's machine.
            let image: String
            /// In pixels; nil where the server doesn't know it.
            var size: Size?
            /// What it is. Nil from a server that only has pictures.
            var kind: Showing?
            /// What a recording is called, and how long it is, as far as the server says so.
            var name: String?
            var seconds: Double?

            var showing: Showing { kind ?? Showing(onCard: image) }
            var title: String { name?.trimmed ?? Showing.name(of: image) }
        }

        struct Question: Equatable, Sendable, Decodable, Identifiable {
            let id: String
            let prompt: String
            let multiSelect: Bool
            let allowFreeText: Bool
            /// Whether there has to be an answer, as there does if it isn't said.
            var isRequired: Bool?
            let options: [Option]
        }

        /// Where it comes from.
        enum Source: Equatable, Sendable {
            case interaction(id: String)
            case card(itemID: String)
            case thread
        }

        /// The same from one read to the next.
        let id: String
        let kind: Kind
        let threadID: String
        let projectID: String
        var projectName: String?
        /// The thread's.
        let title: String
        /// Nil from a server that doesn't say.
        var look: ThreadLook?
        /// The one it belongs to, or the thread itself if it is one.
        var coordinator: Coordinator?
        let since: Date
        let text: String
        var links = CardLinks()
        /// Where it can be done; anywhere if there are none.
        var devices: [Device] = []
        /// For small places; nil if there are no few words for it.
        var short: String?
        var detail: String?
        var detailLinks = CardLinks()
        /// To see before one answers. Their places in here are what the server knows them by.
        var contextImages: [ContextImage] = []
        var options: [Option] = []
        var recommended: String?
        var multiSelect = false
        var allowsText = false
        /// How many workers it holds up; 0 if none, or if that isn't known.
        var waiting = 0
        /// Several questions that want one answer.
        var questions: [Question]?
        var source: Source = .thread
        /// Whether an answer can be given here, not only in the thread.
        var isAnswerable = true
        /// Whether whoever asked goes on without an answer if told so.
        var isDeclinable = false

        /// Whether it's one of the things on a thread's card. Others are about the
        /// thread itself, or what its agent stopped for.
        var isOnCard: Bool { if case .card = source { true } else { false } }

        /// The thread that asks, for the colour of what answers it.
        var asker: ThreadLook {
            look ?? ThreadLook(threadID: threadID, name: projectName ?? title, isAlone: projectName == nil)
        }

        /// The one whose name it has.
        var shown: ThreadLook {
            guard let coordinator else { return asker }
            return coordinator.look
                ?? ThreadLook(threadID: coordinator.threadID, name: projectName ?? title, isAlone: true)
        }

        /// Who asks: the coordinator, or a thread without one.
        var name: String { (coordinator?.title ?? title).withoutCoordinator }
        /// The thread of that name.
        var paceID: String { coordinator?.threadID ?? threadID }
    }
}

extension Attention {
    /// What the person goes through one by one. Small things only they can do
    /// lie together on one card.
    enum Stop: Equatable, Sendable, Identifiable {
        case one(Entry)
        case loose([Entry])

        var id: String {
            switch self {
            case .one(let entry): entry.id
            case .loose: "loose"
            }
        }

        var entries: [Entry] {
            switch self {
            case .one(let entry): [entry]
            case .loose(let entries): entries
            }
        }

        var kind: Entry.Kind {
            switch self {
            case .one(let entry): entry.kind
            case .loose: .loose
            }
        }
    }

    var stops: [Stop] { Self.stops(entries) }

    static func stops(_ entries: [Entry]) -> [Stop] {
        let sorted = entries.sorted(by: Entry.comesBefore)
        let loose = sorted.filter { $0.kind == .loose }
        return sorted.filter { $0.kind != .loose }.map(Stop.one)
            + (loose.isEmpty ? [] : [.loose(loose)])
    }

    /// The same, with what belongs to one coordinator or thread in front.
    /// Nothing is hidden: the others follow.
    func stops(first threadID: String) -> [Stop] {
        let isMine = { (entry: Entry) in entry.belongs(to: threadID) }
        let all = stops.map { stop in
            guard case .loose(let entries) = stop else { return stop }
            return .loose(entries.filter(isMine) + entries.filter { !isMine($0) })
        }
        return all.filter { $0.entries.contains(where: isMine) }
            + all.filter { !$0.entries.contains(where: isMine) }
    }

    /// Where to go on: to the same one while it waits, then to the next of
    /// those that did when it was last there.
    static func successor(of id: Stop.ID?, in stops: [Stop], before: [Stop.ID]) -> Stop.ID? {
        guard let id, let place = before.firstIndex(of: id) else { return stops.first?.id }
        let waiting = Set(stops.map(\.id))
        return before[place...].first(where: waiting.contains) ?? stops.first?.id
    }

    /// Without what was answered but not yet sent.
    func settling(_ ids: Set<Entry.ID>) -> Self {
        var rest = self
        rest.entries.removeAll { ids.contains($0.id) }
        rest.elsewhere.removeAll { ids.contains($0.id) }
        return rest
    }

    /// With one that waits again, where it belongs.
    func bringingBack(_ entry: Entry) -> Self {
        guard !(entries + elsewhere).contains(where: { $0.id == entry.id }) else { return self }
        var all = self
        all.later?.removeAll { $0.id == entry.id }
        guard device.shows(entry.devices) else {
            all.elsewhere = (elsewhere + [entry]).sorted(by: Entry.comesBefore)
            return all
        }
        let place = entries.firstIndex { Entry.comesBefore(entry, $0) }
        all.entries.insert(entry, at: place ?? entries.count)
        return all
    }
}

extension Attention.Entry {
    /// What stands still comes first, then what's asked, what could start, and
    /// what only the person can do.
    var rank: Int {
        switch kind {
        case .stuck, .failed: 1
        case .question, .secret, .approval, .plan: 2
        case .ready: 3
        case .loose: 4
        }
    }

    static func comesBefore(_ one: Self, _ other: Self) -> Bool {
        if one.rank != other.rank { return one.rank < other.rank }
        if one.waiting != other.waiting { return one.waiting > other.waiting }
        if one.since != other.since { return one.since < other.since }
        return one.id < other.id
    }

    func belongs(to threadID: String) -> Bool {
        self.threadID == threadID || coordinator?.threadID == threadID
    }
}

extension String {
    /// "Harbor Coordinator" is Harbor wherever it's clear that it is one.
    var withoutCoordinator: String {
        let short = replacing(/\s+[Cc]oordinator$/, with: "")
        return short.isEmpty ? self : short
    }
}

// MARK: - The server's answer

/// Reads what it knows of a list, so that one entry of a newer version's kind
/// doesn't hide the others.
struct KnownElements<Element: Decodable>: Decodable {
    private struct Anything: Decodable {}
    let elements: [Element]

    init(from decoder: any Decoder) throws {
        var list = try decoder.unkeyedContainer()
        var elements: [Element] = []
        while !list.isAtEnd {
            if let element = try? list.decode(Element.self) {
                elements.append(element)
            } else {
                _ = try list.decode(Anything.self)
            }
        }
        self.elements = elements
    }
}

extension KnownElements: Sendable where Element: Sendable {}

extension Attention: Decodable {
    private enum Key: CodingKey {
        case entries, later, covers, held, coordinators, pulls, issues, mergedLastHour, mergedLastDay
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        // An older server has none.
        let looks = try values.decodeIfPresent(KnownElements<ThreadLook>.self, forKey: .covers)
        let known = Dictionary((looks?.elements ?? []).map { ($0.threadID, $0) }) { first, _ in first }
        entries = try values.decode(KnownElements<Entry>.self, forKey: .entries).elements.map { $0.looking(known) }
        later = try values.decodeIfPresent(KnownElements<PutOff>.self, forKey: .later)?.elements
            .map { PutOff(entry: $0.entry.looking(known), until: $0.until) }
        held = try values.decode(KnownElements<HeldAnswer>.self, forKey: .held).elements
        coordinators = try values.decode(Coordinators.self, forKey: .coordinators)
        pulls = try values.decodeIfPresent(Pulls.self, forKey: .pulls)
        issues = try values.decodeIfPresent(Int.self, forKey: .issues)
        mergedLastHour = try values.decodeIfPresent(Int.self, forKey: .mergedLastHour)
        mergedLastDay = try values.decodeIfPresent(Int.self, forKey: .mergedLastDay)
        self = meant(for: .current)
    }
}

extension Attention.Entry {
    fileprivate func looking(_ known: [String: ThreadLook]) -> Self {
        var entry = self
        entry.look = known[threadID]
        entry.coordinator?.look = coordinator.flatMap { known[$0.threadID] }
        return entry
    }
}

extension Attention.PutOff: Decodable {
    private enum Key: CodingKey { case until }

    init(from decoder: any Decoder) throws {
        entry = try .init(from: decoder)
        let time = try decoder.container(keyedBy: Key.self).decode(Double.self, forKey: .until)
        until = Date(timeIntervalSince1970: time / 1000)
    }
}

extension Attention.HeldAnswer: Decodable {
    private enum Key: CodingKey { case answerId, entryId, threadId, label, sendsAt }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        id = try values.decode(String.self, forKey: .answerId)
        entryID = try values.decode(String.self, forKey: .entryId)
        threadID = try values.decode(String.self, forKey: .threadId)
        label = try values.decode(String.self, forKey: .label)
        sendsAt = Date(timeIntervalSince1970: try values.decode(Double.self, forKey: .sendsAt) / 1000)
    }
}

extension Attention.Entry: Decodable {
    private enum Key: CodingKey {
        case id, kind, threadId, projectId, projectName, title, coordinator, since, text, links, short, devices
        case detail, detailLinks, contextImages, options, recommended, multiSelect, allowsText, waiting, questions, source
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        id = try values.decode(String.self, forKey: .id)
        kind = try values.decode(Kind.self, forKey: .kind)
        threadID = try values.decode(String.self, forKey: .threadId)
        projectID = try values.decode(String.self, forKey: .projectId)
        projectName = try values.decodeIfPresent(String.self, forKey: .projectName)
        title = try values.decode(String.self, forKey: .title)
        coordinator = try values.decodeIfPresent(Coordinator.self, forKey: .coordinator)
        since = Date(timeIntervalSince1970: try values.decode(Double.self, forKey: .since) / 1000)
        text = try values.decode(String.self, forKey: .text)
        links = try values.decodeIfPresent(CardLinks.self, forKey: .links) ?? CardLinks()
        short = try values.decodeIfPresent(String.self, forKey: .short)
        devices = try values.decodeIfPresent([Device].self, forKey: .devices) ?? []
        detail = try values.decodeIfPresent(String.self, forKey: .detail)
        detailLinks = try values.decodeIfPresent(CardLinks.self, forKey: .detailLinks) ?? CardLinks()
        // An older server has none.
        contextImages = try values.decodeIfPresent([ContextImage].self, forKey: .contextImages) ?? []
        options = try values.decode([Option].self, forKey: .options)
        recommended = try values.decodeIfPresent(String.self, forKey: .recommended)
        multiSelect = try values.decode(Bool.self, forKey: .multiSelect)
        allowsText = try values.decode(Bool.self, forKey: .allowsText)
        waiting = try values.decode(Int.self, forKey: .waiting)
        questions = try values.decodeIfPresent([Question].self, forKey: .questions)
        source = try values.decode(Source.self, forKey: .source)
        // Only what a plugin asked can be turned down.
        struct Way: Decodable { let via: String? }
        isDeclinable = try values.decode(Way.self, forKey: .source).via == "respond"
    }
}

extension Attention.Entry.ContextImage {
    /// How wide it is for its height, before it's here.
    var shape: Double {
        guard let size, size.width > 0, size.height > 0 else { return showing.shape }
        return size.width / size.height
    }
}

extension Attention.Entry.Coordinator: Decodable {
    private enum Key: CodingKey { case threadId, title }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        threadID = try values.decode(String.self, forKey: .threadId)
        title = try values.decode(String.self, forKey: .title)
    }
}

extension Attention.Entry.Source: Decodable {
    private enum Key: CodingKey { case type, interactionId, itemId }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        switch try values.decode(String.self, forKey: .type) {
        case "interaction":
            self = .interaction(id: try values.decode(String.self, forKey: .interactionId))
        case "card": self = .card(itemID: try values.decode(String.self, forKey: .itemId))
        default: self = .thread
        }
    }
}
