import Foundation

/// What a card has buttons for: answers, which are given right there. All else is in
/// the app, and a tap anywhere on the card leads to it.
struct OneCardOffer: Equatable, Sendable, Identifiable {
    let id: String
    let title: String
    /// Where that's too long.
    var short: String?
    var swatch: String?
    var isMain = false
    let entryID: String

    /// A command longer than this doesn't fit on a card. Nobody should allow what they
    /// can't see.
    static let commandLength = 60

    /// Two lines of a button on a small card, and on a medium one.
    static let smallLength = 26
    static let mediumLength = 64

    /// Up to three.
    static func all(for stop: Attention.Stop) -> [Self] {
        // A step that can be large shouldn't start by a tap in passing.
        guard case .one(let entry) = stop, entry.isAnswerable, !entry.actsFromMenu else { return [] }
        switch entry.kind {
        case .plan: return []
        case .approval where !entry.showsCommand: return []
        case .approval, .question, .ready, .loose, .secret, .stuck, .failed: break
        }
        if let main = entry.mainChoice, !main.isAnswer { return [] }
        let choices = entry.choices.filter(\.isAnswer)
        let main = choices.first(where: \.isMain)
        if let main, main.words.count > mediumLength { return [] }
        var shown = Array(choices.prefix(3))
        if let main, !shown.contains(main) { shown[2] = main }
        return shown.map { choice in
            Self(
                id: choice.id, title: choice.title.withoutColorCode, short: choice.short,
                swatch: choice.swatch, isMain: choice.isMain, entryID: entry.id)
        }
    }

    /// The suggestion, for a card with room for one.
    static func one(for stop: Attention.Stop) -> [Self] {
        all(for: stop).filter { $0.isMain && ($0.short ?? $0.title).count <= smallLength }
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
