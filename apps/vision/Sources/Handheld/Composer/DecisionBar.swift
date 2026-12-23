import SwiftUI

/// What the thread's agent wants decided, in a line above the message box.
struct DecisionBar: View {
    let card: DecisionInbox.Card
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "checklist").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text(card.summary)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(card.outline).font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Decision: \(card.summary)")
        .accessibilityValue(card.outline)
        .accessibilityIdentifier("thread-decision")
    }
}

/// Tells where the line is, for the card to open from it.
struct ThreadDecisionAnchor: ViewModifier {
    let shell: WebShell

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self) {
            $0.frame(in: .global)
        } action: {
            shell.composer.cardFrame = $0
        }
    }
}

/// Lies behind the page, and opens the card where the line above the message
/// box is, which has no view controller of its own to open one from.
struct ThreadDecisionPlace: View {
    let shell: WebShell

    var body: some View {
        GeometryReader { proxy in
            let place = proxy.frame(in: .global)
            let line = shell.composer.cardFrame.offsetBy(dx: -place.minX, dy: -place.minY)
            Color.clear.modifier(
                ThreadDecisionPopover(shell: shell, anchor: .rect(.rect(line))))
        }
    }
}
