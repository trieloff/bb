import Foundation

/// What a card has buttons for. Whatever can't be done here is a link into the app that
/// looks like one.
struct OneCardOffer: Equatable, Sendable, Identifiable {
    enum Way: Equatable, Sendable {
        case answer(entryID: String, choiceID: String)
        case open(URL)
    }

    let id: String
    let title: String
    /// Where that's too long.
    var short: String?
    var swatch: String?
    var isMain = false
    let way: Way

    /// A command longer than this doesn't fit on a card. Nobody should allow what they
    /// can't see.
    static let commandLength = 60

    /// Two lines of a button on a small card, and on a medium one.
    static let smallLength = 26
    static let mediumLength = 64

    /// Up to three, or the one that leads into the app.
    static func all(for stop: Attention.Stop) -> [Self] {
        guard case .one(let entry) = stop else {
            return [link("Open", to: stop)]
        }
        guard entry.isAnswerable else { return [link("Open", to: stop)] }
        // A step that can be large shouldn't start by a tap in passing.
        if entry.actsFromMenu { return [link("\(entry.mainChoice?.short ?? "Open")…", to: stop)] }
        switch entry.kind {
        case .secret, .stuck, .failed: break
        case .plan: return [link("Read the plan", short: "Read it", to: stop)]
        case .approval where !entry.showsCommand: return [link("Read it", to: stop)]
        case .approval, .question, .ready, .loose: break
        }
        if let main = entry.mainChoice, !main.isAnswer {
            return [link(main.title, short: main.short, to: stop)]
        }
        let choices = entry.choices.filter(\.isAnswer)
        guard !choices.isEmpty else { return [link("Answer", to: stop)] }
        let main = choices.first(where: \.isMain)
        if let main, main.words.count > mediumLength { return [link("Answer", to: stop)] }
        var shown = Array(choices.prefix(3))
        if let main, !shown.contains(main) { shown[2] = main }
        return shown.map { choice in
            Self(
                id: choice.id, title: choice.title.withoutColorCode, short: choice.short,
                swatch: choice.swatch, isMain: choice.isMain,
                way: .answer(entryID: entry.id, choiceID: choice.id))
        }
    }

    /// For a card with room for one: the suggestion, or the way to all of them.
    static func one(for stop: Attention.Stop) -> Self {
        guard let main = all(for: stop).first(where: \.isMain),
            (main.short ?? main.title).count <= smallLength
        else { return link("Answer", to: stop) }
        return main
    }

    static func link(_ title: String, short: String? = nil, to stop: Attention.Stop) -> Self {
        Self(
            id: "open", title: title, short: short, isMain: true,
            way: .open(stop.entries.first.map(AppLink.inbox) ?? AppLink.inbox))
    }
}

extension Attention.Entry {
    /// Whether a card can show all of what it wants to run.
    var showsCommand: Bool {
        guard let detail else { return false }
        return detail.count <= OneCardOffer.commandLength && !detail.contains("\n")
    }
}

extension AttentionChoice {
    fileprivate var isAnswer: Bool { if case .answer = effect { true } else { false } }
    fileprivate var words: String { short ?? title.withoutColorCode }
}
