import SwiftUI

/// What could go where the cursor is: the threads, files or commands the page
/// finds for what's being written.
struct SuggestionList: View {
    let composer: PageComposer

    #if os(visionOS)
        private static let rowHeight = 60.0
        private static let maximumHeight = 380.0
    #else
        private static let rowHeight = 50.0
        private static let maximumHeight = 300.0
    #endif
    private static let radius = 24.0
    private static let lineRadius = 22.0

    var body: some View {
        if let suggestions = composer.suggestions {
            if composer.isFoldedAcross {
                line(suggestions)
            } else {
                list(suggestions)
            }
        }
    }

    private var query: String {
        composer.written.map { SuggestionMatch.query(in: $0.parts, at: $0.from) } ?? ""
    }

    private func list(_ suggestions: PageComposer.State.Suggestions) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let note = suggestions.note { words(note, isError: suggestions.isError) }
                    ForEach(suggestions.groups, id: \.title) { group in
                        Text(group.title)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Shade.softWords)
                            .padding(.horizontal, 12)
                            .padding(.top, 10)
                            .padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                            .id(group.title)
                        ForEach(group.items) { row($0) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
                .onGeometryChange(for: Double.self) { $0.size.height } action: {
                    composer.suggestionsHeight = min($0, Self.maximumHeight)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("suggestions")
            .onChange(of: suggestions.current?.id) { _, id in
                // The first one comes with the line above it.
                let first = suggestions.groups.first
                if let first, first.items.first?.id == id {
                    reader.scrollTo(first.title)
                } else if let id {
                    reader.scrollTo(id)
                }
            }
        }
        .clipShape(.rect(cornerRadius: Self.radius))
        .floatsSolidly(in: .rect(cornerRadius: Self.radius))
    }

    /// Standing like a laptop there's only room for one line above the keyboard,
    /// and with that what's written stays where it is.
    private func line(_ suggestions: PageComposer.State.Suggestions) -> some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if let note = suggestions.note {
                        words(note, isError: suggestions.isError)
                            .floatsSolidly(in: .rect(cornerRadius: Self.lineRadius))
                    }
                    ForEach(suggestions.groups.flatMap(\.items)) { chip($0) }
                }
                .onGeometryChange(for: Double.self) { $0.size.height } action: {
                    composer.suggestionsHeight = $0
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .accessibilityIdentifier("suggestions")
            .onChange(of: suggestions.current?.id) { _, id in
                if let id { reader.scrollTo(id) }
            }
        }
    }

    private func words(_ note: String, isError: Bool) -> some View {
        Text(note)
            .font(.subheadline)
            .foregroundStyle(isError ? Shade.alarming : Shade.softWords)
            .padding(.horizontal, 12)
            .frame(minHeight: Self.rowHeight)
    }

    private func row(_ item: PageComposer.Control) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius - 7)
        return button(item) {
            label(item)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(minHeight: Self.rowHeight)
                .background(item.isOn ? Shade.linkGround : Shade(.clear), in: shape)
                .contentShape(.rect)
                .lightsUp(in: shape)
        }
    }

    private func chip(_ item: PageComposer.Control) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.lineRadius)
        return button(item) {
            label(item)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: 56)
                .frame(maxWidth: 290)
                .fixedSize()
                .background(item.isOn ? Shade.linkGround : Shade(.clear), in: shape)
                .floatsSolidly(in: shape)
                .contentShape(.rect)
                .lightsUp(in: shape)
        }
    }

    private func button(
        _ item: PageComposer.Control, @ViewBuilder label: () -> some View
    ) -> some View {
        Button {
            composer.take(item)
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .id(item.id)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(item.isOn ? [.isButton, .isSelected] : .isButton)
    }

    /// The page has a person for a thread, which here stands for people only.
    @ViewBuilder
    private func icon(_ item: PageComposer.Control) -> some View {
        if item.icon == "UserRound" {
            Image(systemName: "bubble.left.and.bubble.right").font(.system(size: 18))
        } else {
            ControlIcon(control: item, side: 18)
        }
    }

    private func label(_ item: PageComposer.Control) -> some View {
        HStack(spacing: 12) {
            icon(item)
                .foregroundStyle(Shade.softWords)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 1) {
                MarkedTitle(title: item.title, query: query)
                    .font(.body)
                    .lineLimit(1)
                if let detail = item.label {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Shade.softWords)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }
}

/// A name with the letters that were found in it bold and in a colour.
private struct MarkedTitle: View {
    @Environment(\.self) private var environment
    let title: String
    let query: String

    var body: some View {
        var text = AttributedString(title)
        for range in SuggestionMatch.ranges(of: query, in: title) {
            guard let part = Range(range, in: text) else { continue }
            text[part].foregroundColor = Shade.link.resolve(in: environment)
            text[part].inlinePresentationIntent = .stronglyEmphasized
        }
        return Text(text)
    }
}
