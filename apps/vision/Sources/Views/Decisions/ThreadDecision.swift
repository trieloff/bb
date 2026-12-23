import SwiftUI

/// The card of the thread a page shows, up close.
struct ThreadDecisionPanel: View {
    @Environment(\.dismiss) private var dismiss
    let board: ThreadBoard
    let card: DecisionInbox.Card
    @State private var request: DecisionRequest?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(card.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    DecisionCardItems(board: board, card: card) { request = $0 }.sizesDecisions()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("Decision")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentsDecisions($request)
        #if os(visionOS)
            .frame(width: 520, height: 560)
        #else
            // The size of a popover; a sheet has its own.
            .frame(idealWidth: 420, idealHeight: 520)
            .presentationDetents([.medium, .large])
            // The conversation has the reasons, and can still be read.
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        #endif
    }
}

/// Shows the panel for the card of a page's thread while it's asked for.
struct ThreadDecisionPopover: ViewModifier {
    @Environment(AppModel.self) private var model
    let shell: WebShell
    let anchor: PopoverAttachmentAnchor
    /// The card as it was last, to stay while the last of it settles.
    @State private var shown: DecisionInbox.Card?

    func body(content: Content) -> some View {
        content
            .popover(isPresented: isPresented, attachmentAnchor: anchor) {
                if let shown { ThreadDecisionPanel(board: model.board, card: shown) }
            }
            .onChange(of: shell.card, initial: true) { _, card in
                if let card, card.isOpen {
                    shown = card
                    return
                }
                if card != nil { shown = card }
                guard shell.isShowingCard else { return }
                // Long enough to see the tick.
                Task {
                    try? await Task.sleep(for: .seconds(card == nil ? 0 : 0.8))
                    if shell.card?.isOpen != true { shell.isShowingCard = false }
                }
            }
    }

    private var isPresented: Binding<Bool> {
        Binding { shell.isShowingCard && shown != nil } set: { shell.isShowingCard = $0 }
    }
}
