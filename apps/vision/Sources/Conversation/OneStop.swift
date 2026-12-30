import SwiftUI

/// What VoiceOver says of a card, and what can be done with it.
struct SpokenCard {
    var label = ""
    var value = ""
    var traits: AccessibilityTraits = .isButton
    /// What a double tap does.
    var open: (() -> Void)?
    var others: [Other] = []
    /// What a swipe up or down does, if it's no place among several.
    var adjust: ((_ isOn: Bool) -> Void)?

    struct Other {
        let name: String
        let action: () -> Void
    }
}

extension SpokenCard {
    /// Several that lie on one card, such as a link and what to do with it.
    init(joining parts: [SpokenCard]) {
        func joined(_ words: KeyPath<SpokenCard, String>) -> String {
            parts.map { $0[keyPath: words] }.filter { !$0.isEmpty }.joined(separator: ", ")
        }
        self.init(
            label: joined(\.label), value: joined(\.value), traits: parts.first?.traits ?? [],
            open: parts.compactMap(\.open).first, others: parts.flatMap(\.others))
    }
}

/// A place among several that a swipe up or down changes.
struct SpokenPlace {
    let index: Int
    let count: Int
    let move: (_ steps: Int) -> Void
}

extension EnvironmentValues {
    /// For tests, as nothing but the system can turn VoiceOver on.
    @Entry var pretendsVoiceOver = false

    /// Whether what belongs together, such as a gallery or a table, is one thing to go to, with
    /// its parts a swipe up or down away. That's for VoiceOver alone: voices, keys and
    /// switches that control the app need each part by itself.
    var groupsForVoiceOver: Bool { accessibilityVoiceOverEnabled || pretendsVoiceOver }
}

/// The cards of a strip in words, by their id there.
struct SpokenCards: PreferenceKey {
    struct Named {
        var id: AnyHashable?
        let card: SpokenCard
    }

    static var defaultValue: [Named] { [] }
    static func reduce(value: inout [Named], nextValue: () -> [Named]) { value += nextValue() }
}

extension View {
    /// Says what this is in a strip, instead of what's in it.
    func speaks(_ card: @autoclosure @escaping () -> SpokenCard) -> some View {
        modifier(Speaks(card: card))
    }

    /// Has all that this said of itself count as the card with that id.
    func speaks(as id: some Hashable) -> some View {
        transformPreference(SpokenCards.self) { cards in
            guard !cards.isEmpty else { return }
            cards = [.init(id: AnyHashable(id), card: SpokenCard(joining: cards.map(\.card)))]
        }
    }

    /// Has nothing in it be said, as `SearchShortcuts` does for its keys.
    @ViewBuilder
    func isSilent(_ isOn: Bool = true) -> some View {
        if isOn { accessibilityElement(children: .ignore).accessibilityHidden(true) } else { self }
    }

    /// One thing for VoiceOver, whatever is in it.
    func isOneStop(_ card: @autoclosure @escaping () -> SpokenCard, place: SpokenPlace? = nil) -> some View {
        modifier(OneStop(card: card, place: place))
    }
}

private struct Speaks: ViewModifier {
    @Environment(\.groupsForVoiceOver) private var isOn
    let card: () -> SpokenCard

    func body(content: Content) -> some View {
        let card = isOn ? card() : nil
        content.transformPreference(SpokenCards.self) { cards in
            if let card { cards = [.init(card: card)] }
        }
    }
}

private struct OneStop: ViewModifier {
    @Environment(\.groupsForVoiceOver) private var isOn
    let card: () -> SpokenCard
    let place: SpokenPlace?

    func body(content: Content) -> some View {
        content
            .isSilent(isOn)
            .overlay { if isOn { SpokenStop(card: card(), place: place) } }
    }
}

/// The one thing VoiceOver goes to. It stays the same while its words change, so that it
/// isn't lost under someone who goes through a strip.
struct SpokenStop: View {
    let card: SpokenCard
    var place: SpokenPlace?

    var body: some View {
        if let place, place.count > 1 {
            stop("\(place.index + 1) of \(place.count)").accessibilityAdjustableAction { way in
                let next = place.index + (way == .increment ? 1 : -1)
                if (0..<place.count).contains(next) { place.move(next - place.index) }
            }
        } else if let adjust = card.adjust {
            stop(nil).accessibilityAdjustableAction { adjust($0 == .increment) }
        } else {
            stop(nil)
        }
    }

    private func stop(_ place: String?) -> some View {
        Color.clear.allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(card.label)
            .accessibilityValue([card.value, place ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityAddTraits(card.traits)
            .accessibilityAction { card.open?() }
            .accessibilityActions {
                ForEach(card.others.indices, id: \.self) { index in
                    Button(card.others[index].name, action: card.others[index].action)
                }
            }
            .accessibilityIdentifier("one-stop")
    }
}
