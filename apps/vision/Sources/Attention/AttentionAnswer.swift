import Foundation

/// What the person does about an entry.
struct AttentionAnswer: Equatable, Sendable {
    /// The server's own words for them.
    enum Action: String, Sendable, Encodable {
        case answer, run, done, handBack, retry, ask, allow, allowAlways, deny, decline, later
        case resume = "continue"
    }

    struct Reply: Equatable, Sendable, Encodable {
        var selected: [String] = []
        var freeText: String?
        var isEmpty: Bool { selected.isEmpty && (freeText ?? "").isEmpty }
    }

    /// One that goes along, where the server keeps it.
    struct Picture: Equatable, Sendable, Encodable {
        let path: String
        var sourceProjectId: String?
    }

    let entryID: Attention.Entry.ID
    let action: Action
    var values: [String] = []
    var text: String?
    /// One for each of several questions, by the question's id.
    var replies: [String: Reply] = [:]
    /// What the person drew on the designs to choose from.
    var pictures: [Picture] = []
    /// When what's put off comes back.
    var until: Date?

    /// How long it can be taken back, everywhere.
    static let holdTime: TimeInterval = 5
}

extension AttentionAnswer: Encodable {
    private enum Key: String, CodingKey {
        case entryId, action, values, text, answers, pictures, until, holdSeconds
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        try values.encode(entryID, forKey: .entryId)
        try values.encode(action, forKey: .action)
        if !self.values.isEmpty { try values.encode(self.values, forKey: .values) }
        try values.encodeIfPresent(text, forKey: .text)
        if !replies.isEmpty { try values.encode(replies, forKey: .answers) }
        if !pictures.isEmpty { try values.encode(pictures, forKey: .pictures) }
        try values.encodeIfPresent(
            until.map { Int($0.timeIntervalSince1970 * 1000) }, forKey: .until)
        try values.encode(Int(Self.holdTime), forKey: .holdSeconds)
    }
}

/// What the server says to an answer.
struct AttentionReceipt: Equatable, Sendable, Decodable {
    let ok: Bool
    var reason: String?
    var answerId: String?
    /// In milliseconds since 1970.
    var sendsAt: Double?
}

/// One of the things the person can do about an entry, as a row under its card
/// or a button on it.
struct AttentionChoice: Equatable, Sendable, Identifiable {
    enum Effect: Equatable, Sendable {
        case answer(AttentionAnswer)
        /// Opens the native form for keys and passwords.
        case enterSecret
        case readPlan
        /// Opens the form for several questions, or for several answers to one.
        case answerQuestions
        /// Lets the person write what should be different.
        case write(AttentionAnswer.Action)
        case openThread
    }

    let id: String
    let title: String
    /// For buttons in small places.
    var short: String?
    var subtitle: String?
    let symbol: String
    /// An address, or a file on the thread's machine.
    var picture: String?
    /// A colour named in the option, to show beside it.
    var swatch: String?
    /// The suggested one, filled. There's one at most.
    var isMain = false
    let effect: Effect
    /// Says that it was done, while it can be taken back.
    var receipt = ""
}

/// What an answer is called and its sign: the same in the Inbox, in a thread, and outside
/// of the app.
struct AnswerWords: Equatable, Sendable {
    let title: String
    /// For buttons in small places.
    var short: String?
    let symbol: String
    /// Whether it's the suggested one. Of an approval none is: an agent that asks first isn't
    /// sure itself.
    var isMain = false
    var receipt = ""

    static let allowOnce = Self(
        title: "Allow once", short: "Allow", symbol: "checkmark", receipt: "Allowed once")
    static let allowAlways = Self(
        title: "Always allow here", short: "Always", symbol: "checkmark.circle.fill",
        receipt: "Allowed here")
    static let deny = Self(title: "Don’t allow", symbol: "xmark", receipt: "Not allowed")
    static let startPlan = Self(
        title: "Start", symbol: "play.fill", isMain: true, receipt: "Plan started")
    static let changePlan = Self(
        title: "Change…", short: "Change", symbol: "pencil", receipt: "Back to planning")
    static let enterKey = Self(title: "Enter it", symbol: "key.fill", isMain: true)
    static let skip = Self(title: "Skip", symbol: "arrow.forward.to.line", receipt: "Skipped")
}

extension AttentionChoice {
    init(id: String, _ words: AnswerWords, effect: Effect) {
        self.init(
            id: id, title: words.title, short: words.short, symbol: words.symbol, isMain: words.isMain,
            effect: effect, receipt: words.receipt)
    }

    /// Whether its sign says something. An answer to a question only has its words.
    var hasTellingSign: Bool {
        if symbol != "checkmark" { return true }
        return if case .answer(let answer) = effect { answer.action != .answer } else { false }
    }
}

extension Attention.Entry {
    /// What the person can do, the suggested one among them.
    var choices: [AttentionChoice] {
        guard isAnswerable else {
            var choice = openThread
            choice.isMain = true
            return [choice]
        }
        return switch kind {
        case .question: questionChoices
        case .secret: secretChoices
        case .approval: approvalChoices
        case .plan: planChoices
        case .ready:
            [
                .init(
                    id: "run", title: "Run", symbol: "play.fill", isMain: true,
                    effect: .answer(act(.run)), receipt: "\(name) starts"),
                .init(
                    id: "handBack", title: "Dismiss", symbol: "xmark",
                    effect: .answer(act(.handBack)), receipt: "Dismissed"),
                openThread,
            ]
        case .loose:
            [
                .init(
                    id: "done", title: "Done", symbol: "checkmark", isMain: true,
                    effect: .answer(act(.done)), receipt: "Done"),
                .init(
                    id: "handBack", title: "Hand back", symbol: "arrow.uturn.backward",
                    effect: .answer(act(.handBack)), receipt: "Back to \(name)"),
            ]
        case .stuck: stuckChoices
        case .failed:
            [
                .init(
                    id: "retry", title: "Try again", symbol: "arrow.clockwise", isMain: true,
                    effect: .answer(act(.retry)), receipt: "Tries again"),
                .init(
                    id: "done", title: "Leave it", symbol: "checkmark",
                    effect: .answer(act(.done)), receipt: "Left"),
                openThread,
            ]
        }
    }

    var mainChoice: AttentionChoice? { choices.first(where: \.isMain) }

    /// Whether its answers are in a menu where there's only a line for it, as at the head of
    /// a message box. A step that can be large shouldn't start by a tap in passing.
    var actsFromMenu: Bool { isAnswerable && (kind == .ready || kind == .loose) }

    /// What to offer in the row for writing; nil where words aren't an answer.
    var writtenAction: AttentionAnswer.Action? {
        guard isAnswerable else { return nil }
        return switch kind {
        case .question: allowsText && questions == nil ? .answer : nil
        case .plan: options.contains { $0.value == "deny" } ? .deny : nil
        case .stuck, .ready, .failed: .ask
        case .secret, .approval, .loose: nil
        }
    }

    func act(_ action: AttentionAnswer.Action, text: String? = nil) -> AttentionAnswer {
        .init(entryID: id, action: action, text: text)
    }

    func putOff(until date: Date) -> AttentionAnswer {
        .init(entryID: id, action: .later, until: date)
    }

    func pick(_ values: [String], text: String? = nil) -> AttentionAnswer {
        .init(entryID: id, action: .answer, values: values, text: text)
    }

    private var openThread: AttentionChoice {
        .init(
            id: "thread", title: "Open thread", short: "Open", symbol: "arrow.up.right",
            effect: .openThread)
    }

    private var questionChoices: [AttentionChoice] {
        if let questions, questions.count > 1 {
            return [
                .init(
                    id: "questions", title: "Answer", symbol: "list.bullet", isMain: true,
                    effect: .answerQuestions)
            ]
        }
        if multiSelect {
            return [
                .init(
                    id: "questions", title: "Choose…", symbol: "list.bullet", isMain: true,
                    effect: .answerQuestions)
            ]
        }
        guard !options.isEmpty else {
            return allowsText ? [] : [openThread]
        }
        return options.map { option in
            AttentionChoice(
                id: option.value, title: option.label,
                subtitle: option.description, symbol: "checkmark",
                picture: option.isPictured ? option.image : nil,
                swatch: option.label.colorCode, isMain: option.value == recommended,
                effect: .answer(pick([option.value])),
                receipt: option.label.count > 18 ? "Sent" : "\(option.label) sent")
        }
    }

    private var secretChoices: [AttentionChoice] {
        [
            .init(id: "secret", .enterKey, effect: .enterSecret),
            .init(id: "decline", .skip, effect: .answer(act(.decline))),
        ]
    }

    private var approvalChoices: [AttentionChoice] {
        let known = options.compactMap { option -> AttentionChoice? in
            switch option.value {
            case "allow":
                .init(id: option.value, .allowOnce, effect: .answer(act(.allow)))
            case "allowAlways":
                .init(id: option.value, .allowAlways, effect: .answer(act(.allowAlways)))
            case "deny":
                .init(id: option.value, .deny, effect: .answer(act(.deny)))
            default: nil
            }
        }
        return known.isEmpty ? [openThread] : known
    }

    private var planChoices: [AttentionChoice] {
        let accepts = Set(options.map(\.value))
        guard accepts.contains("allow") else { return [openThread] }
        return [
            .init(id: "allow", .startPlan, effect: .answer(act(.allow))),
            .init(
                id: "plan", title: "Read", symbol: "text.alignleft",
                effect: .readPlan),
        ]
            + (accepts.contains("deny")
                ? [.init(id: "change", .changePlan, effect: .write(.deny))] : [])
    }

    private var stuckChoices: [AttentionChoice] {
        let question = "What’s holding you up? Say what you need, or go on."
        return [
            .init(
                id: "ask", title: "Ask \(name)", symbol: "paperplane.fill", isMain: true,
                effect: .answer(act(.ask, text: question)), receipt: "Asked \(name)"),
            .init(
                id: "continue", title: "Continue", symbol: "arrow.forward",
                effect: .answer(act(.resume)), receipt: "Continues"),
            openThread,
        ]
    }
}

extension String {
    /// A colour written as #RRGGBB, which agents put into options about colours.
    var colorCode: String? {
        firstMatch(of: /#[0-9A-Fa-f]{6}\b/).map { String($0.output) }
    }
}
