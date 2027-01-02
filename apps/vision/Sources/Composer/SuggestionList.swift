import SwiftUI

/// Hangs the suggestions above a message box over what it's for. In the bar that has
/// the box they would be out of its bounds, and get no touches.
struct SuggestionPlace: ViewModifier {
    let shell: WebShell
    let place: MessageBox.Place

    func body(content: Content) -> some View {
        content.overlay {
            let composer = shell.composer(at: place)
            if composer.suggestions != nil {
                HangingSuggestions(composer: composer, isLow: shell.isFoldedAcross)
            }
        }
    }
}

private struct HangingSuggestions: View {
    let composer: Composer
    let isLow: Bool
    @State private var room = SuggestionRoom()

    private static let gap = 8.0

    var body: some View {
        GeometryReader { proxy in
            let area = proxy.frame(in: .global)
            let end = composer.frame.minY - area.minY - Self.gap
            let height = min(room.height, max(0, end - Self.gap))
            SuggestionList(composer: composer, room: $room, isLow: isLow)
                .frame(width: composer.frame.width, height: height)
                .inFront(Lift.panel)
                .offset(x: composer.frame.minX - area.minX, y: end - height)
        }
    }
}

/// How high the list is. It stands on the box, so its first row would move up with each one
/// that comes. For the same word it stays as high as it was, and what comes scrolls in below.
struct SuggestionRoom: Equatable {
    private(set) var height = 0.0
    private var word: SuggestionMatch.Found?

    /// What the rows for a word would take.
    struct Need: Equatable {
        let word: SuggestionMatch.Found?
        let height: Double
    }

    mutating func make(for need: Need, atLeast least: Double, atMost most: Double) {
        guard need.word == nil || need.word != word else { return }
        word = need.word
        height = min(max(need.height, least), most)
    }

    /// For what stands side by side, which never moves up.
    mutating func make(for height: Double) { self = SuggestionRoom(height: height) }
}

/// What they hang above: the box, whatever stands on it.
struct HoldsSuggestions: ViewModifier {
    let composer: Composer

    func body(content: Content) -> some View {
        content.background {
            Color.clear.allowsHitTesting(false)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                    composer.frame = $0
                }
                // For another thread the box stays, and as it doesn't move, that thread's
                // composer would never hear where it is.
                .id(ObjectIdentifier(composer))
        }
    }
}

/// What could go where the cursor is: the threads, files or commands there are for
/// what's being written.
struct SuggestionList: View {
    @Environment(AppModel.self) private var model
    let composer: Composer
    @Binding var room: SuggestionRoom
    /// Whether there's only room for one line.
    let isLow: Bool

    #if os(visionOS)
        private static let rowHeight = 60.0
        private static let maximumHeight = 380.0
    #else
        private static let rowHeight = 54.0
        private static let maximumHeight = 340.0
    #endif
    /// How many rows there's room for while more may come.
    private static let fewest = 3.0
    @ScaledMetric(relativeTo: .body) private var row = Self.rowHeight
    @ScaledMetric(relativeTo: .footnote) private var heading = 32.0
    private static let padding = 6.0
    private static let radius = 24.0
    private static let lineRadius = 22.0

    var body: some View {
        if let suggestions = composer.suggestions {
            if isLow {
                line(suggestions)
            } else {
                list(suggestions)
            }
        }
    }

    private func list(_ suggestions: PromptSuggestions) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let note = suggestions.note { words(note) }
                    ForEach(suggestions.groups, id: \.id) { group in
                        Text(group.title)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Shade.softWords)
                            .padding(.horizontal, 12)
                            .padding(.top, 10)
                            .padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                            .id(group.id)
                        ForEach(group.items) { row($0) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Self.padding)
                .onGeometryChange(for: SuggestionRoom.Need.self) { [word = suggestions.about] in
                    .init(word: word, height: $0.size.height)
                } action: {
                    let least = suggestions.isAll ? 0 : heading + Self.fewest * row + 2 * Self.padding
                    room.make(for: $0, atLeast: least, atMost: Self.maximumHeight)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("suggestions")
            .onChange(of: suggestions.current) { _, id in
                // The first one comes with the line above it.
                let first = suggestions.groups.first
                if let first, first.items.first?.id == id {
                    reader.scrollTo(first.id)
                } else if let id {
                    reader.scrollTo(id)
                }
            }
            // Another word begins at the top.
            .onChange(of: suggestions.about) {
                if let first = suggestions.groups.first { reader.scrollTo(first.id, anchor: .top) }
            }
        }
        .clipShape(.rect(cornerRadius: Self.radius))
        .floatsSolidly(in: .rect(cornerRadius: Self.radius))
    }

    /// Standing like a laptop there's only room for one line above the keyboard,
    /// and with that what's written stays where it is.
    private func line(_ suggestions: PromptSuggestions) -> some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(alignment: .bottom, spacing: 8) {
                    if let note = suggestions.note {
                        words(note)
                            .floatsSolidly(in: .rect(cornerRadius: Self.lineRadius))
                    }
                    ForEach(suggestions.groups.flatMap(\.items)) { chip($0) }
                }
                .onGeometryChange(for: Double.self) { $0.size.height } action: {
                    room.make(for: $0)
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .accessibilityIdentifier("suggestions")
            .onChange(of: suggestions.current) { _, id in
                if let id { reader.scrollTo(id) }
            }
        }
    }

    private func words(_ note: String) -> some View {
        Text(note)
            .font(.subheadline)
            .foregroundStyle(Shade.softWords)
            .padding(.horizontal, 12)
            .frame(minHeight: Self.rowHeight)
    }

    private func row(_ item: PromptSuggestions.Item) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius - 7)
        return button(item) {
            label(item)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(minHeight: Self.rowHeight)
                .background(isCurrent(item) ? Shade.hollow : Shade(.clear), in: shape)
                .contentShape(.rect)
                .lightsUp(in: shape)
        }
    }

    private func chip(_ item: PromptSuggestions.Item) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.lineRadius)
        return button(item) {
            label(item)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: 56)
                .frame(maxWidth: 290)
                .fixedSize()
                .background(isCurrent(item) ? Shade.hollow : Shade(.clear), in: shape)
                .floatsSolidly(in: shape)
                .contentShape(.rect)
                .lightsUp(in: shape)
        }
    }

    private func button(
        _ item: PromptSuggestions.Item, @ViewBuilder label: () -> some View
    ) -> some View {
        Button {
            composer.take(item)
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .id(item.id)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent(item) ? [.isButton, .isSelected] : .isButton)
    }

    private func isCurrent(_ item: PromptSuggestions.Item) -> Bool {
        composer.suggestions?.current == item.id
    }

    private func label(_ item: PromptSuggestions.Item) -> some View {
        let place = SuggestedPlace(item, on: model.board)
        return HStack(spacing: 12) {
            SuggestionSign(item: item)
                .frame(width: SuggestionSign.most)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                MarkedTitle(item: item, name: place.name)
                    .font(.body)
                    .lineLimit(1)
                if place.detail != nil || item.isArchived {
                    HStack(spacing: 6) {
                        if let detail = place.detail { Text(detail).truncationMode(.middle) }
                        if item.isArchived { EndingLabel(ending: model.board.ending).fixedSize() }
                    }
                    .font(.footnote)
                    .foregroundStyle(Shade.softWords)
                    .lineLimit(1)
                }
            }
        }
    }
}

/// What a suggestion is called, and what tells it from others of that name.
@MainActor
struct SuggestedPlace {
    let name: String
    let detail: String?

    init(_ item: PromptSuggestions.Item, on board: ThreadBoard) {
        if item.isCoordinator {
            // Its sign says what it is.
            let name = item.title.withoutCoordinator
            self.name = name
            detail = item.detail.flatMap {
                $0.localizedCaseInsensitiveCompare(name) == .orderedSame ? nil : $0
            }
        } else {
            name = item.title
            // One that's done with says that instead.
            let thread = item.threadID.flatMap(board.thread).flatMap { $0.archivedAt == nil ? $0 : nil }
            detail = thread.flatMap(board.place)?.withoutCoordinator ?? item.detail
        }
    }
}

/// What stands for a thread or a project everywhere, or the sign of what else there is.
private struct SuggestionSign: View {
    /// Its column's width.
    static let most = 30.0
    let item: PromptSuggestions.Item

    var body: some View {
        if let id = item.threadID {
            ThreadTile(id: id, name: item.title, side: 28, most: Self.most)
        } else if let id = item.projectID {
            ProjectDisc(id: id, name: item.title, side: 26, most: Self.most)
        } else {
            Image(sign: PageMenuIcon.symbol(for: item.icon) ?? "puzzlepiece.extension")
                .foregroundStyle(Shade.softWords)
        }
    }
}

/// A name with the letters that were found in it bold. Colour is for what's mentioned already.
private struct MarkedTitle: View {
    let item: PromptSuggestions.Item
    /// What the title begins with, or all of it.
    let name: String

    var body: some View {
        var text = AttributedString(item.title)
        for range in item.marked {
            guard let part = Range(range, in: text) else { continue }
            text[part].inlinePresentationIntent = .stronglyEmphasized
        }
        let end = text.characters.index(text.startIndex, offsetBy: name.count)
        return Text(AttributedString(text[..<end])).accessibilityLabel(item.title)
    }
}
