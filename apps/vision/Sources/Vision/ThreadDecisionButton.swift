import SwiftUI

/// Opens the card of the page's thread, from the ornament below the window.
struct ThreadDecisionButton: View {
    let shell: WebShell

    var body: some View {
        if let card = shell.card, card.isOpen || shell.isShowingCard {
            Button {
                shell.isShowingCard = true
            } label: {
                Label("Decision", systemImage: "checklist")
            }
            .tint(.orange)
            .help("Decision: \(card.outline)")
            .accessibilityLabel("Decision: \(card.summary)")
            .accessibilityValue(card.outline)
            .accessibilityIdentifier("thread-decision")
            .modifier(ThreadDecisionPopover(shell: shell, anchor: .rect(.bounds)))
        }
    }
}
