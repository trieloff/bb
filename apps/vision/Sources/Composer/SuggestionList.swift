import SwiftUI

/// What could go where the cursor is: the threads, files or commands the page
/// finds for what's being written.
struct SuggestionList: View {
    let composer: PageComposer

    #if os(visionOS)
        private static let rowHeight = 52.0
        private static let maximumHeight = 380.0
    #else
        private static let rowHeight = 44.0
        private static let maximumHeight = 300.0
    #endif

    var body: some View {
        if let suggestions = composer.suggestions {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if let note = suggestions.note {
                            Text(note)
                                .foregroundStyle(
                                    suggestions.isError ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary)
                                )
                                .padding(.horizontal, 12)
                                .frame(minHeight: Self.rowHeight)
                        }
                        ForEach(suggestions.groups, id: \.title) { group in
                            Text(group.title)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 12)
                                .padding(.top, 10)
                                .padding(.bottom, 2)
                                .accessibilityAddTraits(.isHeader)
                                .id(group.title)
                            ForEach(group.items) { row($0) }
                        }
                    }
                    .font(.subheadline)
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
            .clipShape(.rect(cornerRadius: 22))
            .floatsSolidly(in: .rect(cornerRadius: 22))
        }
    }

    private func row(_ item: PageComposer.Control) -> some View {
        Button {
            composer.take(item)
        } label: {
            HStack(spacing: 10) {
                ControlIcon(control: item, side: 16)
                    .foregroundStyle(.secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).lineLimit(1)
                    if let detail = item.label {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(minHeight: Self.rowHeight)
            .background(item.isOn ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: shape)
            .contentShape(.rect)
            .lightsUp(in: shape)
        }
        .buttonStyle(.plain)
        .id(item.id)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(item.isOn ? [.isButton, .isSelected] : .isButton)
    }

    private var shape: some InsettableShape { .rect(cornerRadius: 16) }
}
